import 'package:flutter/material.dart';

import '../data/app_language.dart';
import '../data/models.dart';
import '../theme/app_theme.dart';

/// 批改后、组织者在后台允许查看时打开的页面：
/// 题目、自己当时的作答、以及参考答案。
class QuizReviewPage extends StatelessWidget {
  const QuizReviewPage({super.key, required this.title, required this.items});

  final String title;
  final List<QuizReviewItem> items;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('题目与作答'))),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 32),
        children: <Widget>[
          Text(
            title,
            style: const TextStyle(
              fontSize: 22,
              height: 1.35,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            tr('成绩以组织者批改为准，参考答案只用来对照。'),
            style: TextStyle(
              fontSize: 12.5,
              color: context.colors.textSecondary,
            ),
          ),
          const SizedBox(height: 20),
          for (int i = 0; i < items.length; i += 1)
            _ReviewCard(index: i, item: items[i]),
        ],
      ),
    );
  }
}

class _ReviewCard extends StatelessWidget {
  const _ReviewCard({required this.index, required this.item});

  final int index;
  final QuizReviewItem item;

  @override
  Widget build(BuildContext context) {
    final String answer = item.answer.trim();
    final String key = item.answerKey.trim();
    final bool correct = key.isNotEmpty && !item.isEssay && answer == key;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(16, 15, 16, 16),
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: AppRadius.card,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            tr('第 ${index + 1} 题', 'Question ${index + 1}'),
            style: TextStyle(
              fontSize: 11.5,
              letterSpacing: 0.6,
              color: context.colors.textSecondary,
            ),
          ),
          const SizedBox(height: 7),
          Text(
            item.prompt,
            style: const TextStyle(
              fontSize: 15.5,
              height: 1.6,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 14),
          Text(
            tr('你的作答', 'Your answer'),
            style: TextStyle(
              fontSize: 11.5,
              color: context.colors.textSecondary,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            answer.isEmpty ? tr('（没有作答）', '(no answer)') : answer,
            style: TextStyle(
              fontSize: 14.5,
              height: 1.65,
              fontStyle: answer.isEmpty ? FontStyle.italic : FontStyle.normal,
              color: answer.isEmpty
                  ? context.colors.textSecondary
                  : context.colors.textPrimary,
            ),
          ),
          if (key.isNotEmpty) ...<Widget>[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 11),
              decoration: BoxDecoration(
                color: context.colors.accent.withValues(alpha: 0.08),
                borderRadius: AppRadius.cover,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Text(
                        tr('参考答案', 'Reference answer'),
                        style: TextStyle(
                          fontSize: 11.5,
                          color: context.colors.accent,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (!item.isEssay && answer.isNotEmpty) ...<Widget>[
                        const SizedBox(width: 8),
                        Text(
                          correct
                              ? tr('与你的作答一致', 'Matches your answer')
                              : tr('与你的作答不一致', 'Differs from your answer'),
                          style: TextStyle(
                            fontSize: 11.5,
                            color: correct
                                ? context.colors.accent
                                : context.colors.danger,
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 5),
                  Text(key, style: const TextStyle(fontSize: 14, height: 1.6)),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
