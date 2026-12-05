import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// 后台填的长文本：空行分段，适合简介、信仰告白这类内容。
class ParagraphText extends StatelessWidget {
  const ParagraphText(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final List<String> paragraphs = text
        .split(RegExp(r'\n\s*\n'))
        .map((String item) => item.trim())
        .where((String item) => item.isNotEmpty)
        .toList(growable: false);
    if (paragraphs.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        for (int i = 0; i < paragraphs.length; i += 1)
          Padding(
            padding: EdgeInsets.only(top: i == 0 ? 0 : 10),
            child: Text(
              paragraphs[i],
              style: TextStyle(
                fontSize: 14.5,
                height: 1.75,
                color: context.colors.textSecondary,
              ),
            ),
          ),
      ],
    );
  }
}

/// 一行一条的内容（代表课程、专业背景），超过一行时加小圆点。
class BulletLines extends StatelessWidget {
  const BulletLines(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final List<String> lines = text
        .split('\n')
        .map((String item) => item.trim())
        .where((String item) => item.isNotEmpty)
        .toList(growable: false);
    if (lines.isEmpty) return const SizedBox.shrink();
    if (lines.length == 1) {
      return Text(
        lines.first,
        style: TextStyle(
          fontSize: 14.5,
          height: 1.75,
          color: context.colors.textSecondary,
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        for (final String line in lines)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Container(
                    width: 4,
                    height: 4,
                    decoration: BoxDecoration(
                      color: context.colors.accent,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    line,
                    style: TextStyle(
                      fontSize: 14.5,
                      height: 1.75,
                      color: context.colors.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
