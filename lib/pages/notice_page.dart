import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../data/api.dart';
import '../data/app_language.dart';
import '../data/format.dart';
import '../data/models.dart';
import '../data/session.dart';
import '../theme/app_theme.dart';
import '../widgets/app_widgets.dart';
import '../widgets/pdf_resource_view.dart';
import '../widgets/related_meetings.dart';
import 'meeting_page.dart';

/// 一条课堂通知的全文。打开时再取一次详情，拿到图片、附件和关联聚会。
class NoticePage extends StatefulWidget {
  const NoticePage({super.key, required this.notice});

  final ClassNotice notice;

  @override
  State<NoticePage> createState() => _NoticePageState();
}

class _NoticePageState extends State<NoticePage> {
  late ClassNotice _notice;

  @override
  void initState() {
    super.initState();
    _notice = widget.notice;
    _loadDetail();
  }

  Future<void> _loadDetail() async {
    if (widget.notice.id <= 0) return;
    try {
      final ClassNotice full = await Api.notice(widget.notice.id);
      if (!mounted) return;
      setState(() => _notice = full);
    } catch (_) {
      // 通知正文已经拿到时，详情刷新失败不影响阅读
    }
  }

  void _openMeeting(RelatedMeeting meeting) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext _) => MeetingPage(meetingId: meeting.id),
      ),
    );
  }

  String _assetUrl(String url) {
    if (url.startsWith('http://') || url.startsWith('https://')) return url;
    return '${AppSession.baseUrl}$url';
  }

  void _openImage(List<NoticeAsset> images, int index) {
    final String url = _assetUrl(images[index].url);
    showDialog<void>(
      context: context,
      barrierColor: Colors.black87,
      builder: (BuildContext dialogContext) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(12),
        child: SizedBox(
          width: MediaQuery.sizeOf(dialogContext).width - 24,
          height: MediaQuery.sizeOf(dialogContext).height * 0.78,
          child: Stack(
            children: <Widget>[
              Positioned.fill(
                child: InteractiveViewer(
                  minScale: 1,
                  maxScale: 4,
                  child: CachedNetworkImage(
                    imageUrl: url,
                    httpHeaders: imageHeaders(url),
                    fit: BoxFit.contain,
                    placeholder: (BuildContext _, String _) => const Center(
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    errorWidget: (BuildContext _, String _, Object _) =>
                        const Center(
                          child: Icon(
                            Icons.broken_image_outlined,
                            color: Colors.white70,
                            size: 40,
                          ),
                        ),
                  ),
                ),
              ),
              Positioned(
                top: 0,
                right: 0,
                child: IconButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  icon: const Icon(Icons.close, color: Colors.white),
                  tooltip: tr('关闭'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _images(List<NoticeAsset> images) {
    return SizedBox(
      height: 210,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: images.length,
        separatorBuilder: (BuildContext _, int _) => const SizedBox(width: 10),
        itemBuilder: (BuildContext context, int index) {
          final String url = _assetUrl(images[index].url);
          return GestureDetector(
            onTap: () => _openImage(images, index),
            child: ClipRRect(
              borderRadius: AppRadius.card,
              child: CachedNetworkImage(
                imageUrl: url,
                httpHeaders: imageHeaders(url),
                width: images.length == 1
                    ? MediaQuery.sizeOf(context).width - 44
                    : 278,
                height: 210,
                fit: BoxFit.cover,
                placeholder: (BuildContext _, String _) => Container(
                  color: context.colors.surface,
                  child: const Center(
                    child: SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ),
                ),
                errorWidget: (BuildContext _, String _, Object _) => Container(
                  color: context.colors.surface,
                  child: Icon(
                    Icons.broken_image_outlined,
                    color: context.colors.textSecondary,
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _links(List<NoticeAsset> links) {
    return Container(
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: AppRadius.card,
      ),
      child: Column(
        children: <Widget>[
          for (int i = 0; i < links.length; i += 1) ...<Widget>[
            if (i > 0)
              Divider(
                height: 1,
                color: context.colors.textSecondary.withValues(alpha: 0.12),
              ),
            ListTile(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 2,
              ),
              leading: Icon(Icons.link, color: context.colors.accent, size: 20),
              title: Text(
                links[i].title?.trim().isNotEmpty == true
                    ? links[i].title!
                    : links[i].url,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              trailing: Icon(
                Icons.open_in_new_rounded,
                size: 18,
                color: context.colors.accent,
              ),
              onTap: () => openExternal(context, links[i].url),
            ),
          ],
        ],
      ),
    );
  }

  Widget _files(List<NoticeAsset> files) {
    return Container(
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: AppRadius.card,
      ),
      child: Column(
        children: <Widget>[
          for (int i = 0; i < files.length; i += 1) ...<Widget>[
            if (i > 0)
              Divider(
                height: 1,
                color: context.colors.textSecondary.withValues(alpha: 0.12),
              ),
            ListTile(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 4,
              ),
              leading: Container(
                width: 38,
                height: 44,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: const Color(0xFFB4432F).withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Text(
                  'PDF',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFFB4432F),
                  ),
                ),
              ),
              title: Text(
                files[i].title?.trim().isNotEmpty == true
                    ? files[i].title!
                    : tr('通知附件'),
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              subtitle: Text(tr('点击打开附件')),
              trailing: Icon(
                Icons.chevron_right,
                color: context.colors.textSecondary,
              ),
              onTap: () {
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (BuildContext _) => Scaffold(
                      appBar: AppBar(
                        title: Text(
                          files[i].title?.trim().isNotEmpty == true
                              ? files[i].title!
                              : tr('通知附件'),
                        ),
                      ),
                      body: PdfResourceView(
                        url: _assetUrl(files[i].url),
                        headers: imageHeaders(_assetUrl(files[i].url)),
                        allowBrowserOpen: false,
                      ),
                    ),
                  ),
                );
              },
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final String body = _notice.body.trim();
    return Scaffold(
      appBar: AppBar(title: Text(tr('通知'))),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(22, 14, 22, 40),
        children: <Widget>[
          Text(
            _notice.title,
            style: const TextStyle(
              fontSize: 25,
              height: 1.35,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: <Widget>[
              Icon(
                Icons.campaign_outlined,
                size: 16,
                color: context.colors.textSecondary,
              ),
              const SizedBox(width: 6),
              Text(
                dateTimeLabel(_notice.publishedAt),
                style: TextStyle(
                  fontSize: 12.5,
                  color: context.colors.textSecondary,
                ),
              ),
            ],
          ),
          if (_notice.images.isNotEmpty) ...<Widget>[
            const SizedBox(height: 16),
            _images(_notice.images),
          ],
          const SizedBox(height: 18),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(18, 18, 18, 20),
            decoration: BoxDecoration(
              color: context.colors.surface,
              borderRadius: AppRadius.card,
            ),
            child: Text(
              body.isEmpty ? tr('这条通知没有正文。') : body,
              style: const TextStyle(fontSize: 15.5, height: 1.85),
            ),
          ),
          if (_notice.files.isNotEmpty) ...<Widget>[
            const SizedBox(height: 18),
            _files(_notice.files),
          ],
          if (_notice.links.isNotEmpty) ...<Widget>[
            const SizedBox(height: 18),
            _links(_notice.links),
          ],
          if (_notice.relatedMeetings.isNotEmpty) ...<Widget>[
            const SizedBox(height: 28),
            RelatedMeetingsSection(
              meetings: _notice.relatedMeetings,
              onTap: _openMeeting,
            ),
          ],
        ],
      ),
    );
  }
}
