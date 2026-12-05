import 'package:flutter/material.dart';

import '../data/bible_reference.dart';
import '../pages/bible_reader_page.dart';
import '../theme/app_theme.dart';

/// 一条可点的经文：点一下直接打开读经页，定位到经节。
class BiblePassageLink extends StatelessWidget {
  const BiblePassageLink({
    super.key,
    required this.reference,
    required this.text,
    this.largeText = false,
  });

  final BibleReference reference;
  final String text;

  /// 聚会现场用大字模式打开。
  final bool largeText;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: AppRadius.cover,
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (BuildContext _) => BibleReaderPage(
              book: reference.book,
              chapter: reference.chapter,
              verse: reference.verse,
              largeText: largeText,
            ),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Icon(
                Icons.menu_book_outlined,
                size: 18,
                color: context.colors.accent,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  text,
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.4,
                    color: context.colors.accent,
                  ),
                ),
              ),
              Icon(
                Icons.chevron_right,
                size: 18,
                color: context.colors.textSecondary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
