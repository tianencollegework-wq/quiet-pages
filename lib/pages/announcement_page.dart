import 'package:flutter/material.dart';

import '../data/api.dart';
import '../data/app_language.dart';
import '../data/format.dart';
import '../data/models.dart';
import '../theme/app_theme.dart';
import '../widgets/app_widgets.dart';

/// 公告详情：封面 + 标题 + 分段正文，全部来自后台。
class AnnouncementPage extends StatefulWidget {
  const AnnouncementPage({super.key, required this.id});

  final int id;

  @override
  State<AnnouncementPage> createState() => _AnnouncementPageState();
}

class _AnnouncementPageState extends State<AnnouncementPage> {
  late Future<AnnouncementDetail> _future;

  @override
  void initState() {
    super.initState();
    _future = Api.announcement(widget.id);
  }

  Future<void> _reload() async {
    final Future<AnnouncementDetail> next = Api.announcement(widget.id);
    setState(() => _future = next);
    try {
      await next;
    } catch (_) {
      // 错误由 FutureBuilder 显示
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('公告'))),
      body: FutureBuilder<AnnouncementDetail>(
        future: _future,
        builder:
            (BuildContext context, AsyncSnapshot<AnnouncementDetail> snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const DetailSkeleton();
              }
              if (snapshot.hasError) {
                return ErrorView(
                  message: apiErrorMessage(snapshot.error),
                  onRetry: _reload,
                );
              }

              final AnnouncementDetail item = snapshot.data!;
              return RefreshIndicator(
                onRefresh: _reload,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
                  children: <Widget>[
                    if (item.coverUrl != null)
                      Artwork(
                        colors: AppPalette.cover(item.id),
                        imageUrl: item.coverUrl,
                      ),
                    if (item.coverUrl != null) const SizedBox(height: 22),
                    Text(
                      dateLabel(item.date),
                      style: TextStyle(
                        fontSize: 13,
                        letterSpacing: 1,
                        color: context.colors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      item.title,
                      style: const TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (item.summary != null) ...<Widget>[
                      const SizedBox(height: 10),
                      Text(
                        item.summary!,
                        style: TextStyle(
                          fontSize: 15,
                          height: 1.6,
                          color: context.colors.textSecondary,
                        ),
                      ),
                    ],
                    const SizedBox(height: 24),
                    ...item.paragraphs.map(
                      (String paragraph) => Padding(
                        padding: const EdgeInsets.only(bottom: 14),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Container(
                              width: 6,
                              height: 6,
                              margin: const EdgeInsets.only(top: 9, right: 10),
                              decoration: BoxDecoration(
                                color: context.colors.accent,
                                shape: BoxShape.circle,
                              ),
                            ),
                            Expanded(
                              child: Text(
                                paragraph,
                                style: const TextStyle(
                                  fontSize: 15,
                                  height: 1.7,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
      ),
    );
  }
}
