import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/app_language.dart';
import '../data/models.dart';
import '../theme/app_theme.dart';
import '../widgets/app_widgets.dart';
import '../widgets/text_blocks.dart';
import 'speaker_page.dart';

/// 关于小组：年度主题文字、讲员、简介、信仰、同工和联系方式。
/// 年度主题大图已经放到小组页顶部，这里只保留英文标题和说明。
class AboutPage extends StatelessWidget {
  const AboutPage({
    super.key,
    this.group,
    this.theme,
    this.speakers = const <SpeakerInfo>[],
    this.profile,
  });

  final GroupInfo? group;
  final AnnualTheme? theme;
  final List<SpeakerInfo> speakers;
  final GroupProfile? profile;

  @override
  Widget build(BuildContext context) {
    final GroupProfile? info = profile;
    final String? about = info?.aboutMd;
    final String? beliefs = info?.beliefsMd;
    final String? email = info?.contactEmail;
    final String? wechat = info?.contactWechat;
    final bool hasProfile =
        info?.tagline != null ||
        about != null ||
        beliefs != null ||
        (info?.leaders.isNotEmpty ?? false) ||
        email != null ||
        wechat != null;

    return Scaffold(
      appBar: AppBar(title: Text(tr('关于小组'))),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 36),
        children: <Widget>[
          _AboutHeader(group: group, tagline: info?.tagline),
          if (theme != null) ...<Widget>[
            const SizedBox(height: 22),
            SectionHeader(title: tr('年度主题')),
            const SizedBox(height: 8),
            Text(
              theme!.displayTitle,
              style: const TextStyle(
                fontSize: 16,
                height: 1.35,
                fontWeight: FontWeight.w700,
              ),
            ),
            if (theme!.zh != null && theme!.en != null) ...<Widget>[
              const SizedBox(height: 3),
              Text(
                theme!.en!,
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.45,
                  color: context.colors.textSecondary,
                ),
              ),
            ],
            if (theme!.verse != null) ...<Widget>[
              const SizedBox(height: 8),
              Text(
                tr('主题经文：${theme!.verse}', 'Theme verse: ${theme!.verse}'),
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.55,
                  color: context.colors.textSecondary,
                ),
              ),
            ],
            if (theme!.note != null) ...<Widget>[
              const SizedBox(height: 8),
              Text(
                theme!.note!,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.7,
                  color: context.colors.textSecondary,
                ),
              ),
            ],
          ],
          if (speakers.isNotEmpty) ...<Widget>[
            const SizedBox(height: 26),
            SectionHeader(title: tr('讲员')),
            const SizedBox(height: 4),
            ...speakers.map(
              (SpeakerInfo speaker) => Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _SpeakerTile(speaker: speaker),
              ),
            ),
          ],
          if (about != null) ...<Widget>[
            const SizedBox(height: 22),
            _SectionCard(title: tr('我们是谁'), child: ParagraphText(about)),
          ],
          if (beliefs != null) ...<Widget>[
            const SizedBox(height: 14),
            _SectionCard(title: tr('我们相信'), child: ParagraphText(beliefs)),
          ],
          if (info?.leaders.isNotEmpty ?? false) ...<Widget>[
            const SizedBox(height: 14),
            _SectionCard(
              title: tr('同工'),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  for (final GroupLeader leader in info!.leaders)
                    _LeaderRow(leader: leader),
                ],
              ),
            ),
          ],
          if (email != null || wechat != null) ...<Widget>[
            const SizedBox(height: 14),
            _SectionCard(
              title: tr('联系我们'),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  if (email != null)
                    _ContactRow(
                      icon: Icons.mail_outline,
                      label: tr('邮箱'),
                      value: email,
                      onTap: () => _copy(context, email),
                    ),
                  if (wechat != null)
                    _ContactRow(
                      icon: Icons.chat_bubble_outline,
                      label: tr('微信'),
                      value: wechat,
                      onTap: () => _copy(context, wechat),
                    ),
                ],
              ),
            ),
          ],
          if (!hasProfile && theme == null && speakers.isEmpty) ...<Widget>[
            const SizedBox(height: 40),
            EmptyView(
              text: tr('小组资料还在整理\n有新内容后会显示在这里'),
              icon: Icons.info_outline,
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _copy(BuildContext context, String value) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(tr('已复制'))));
  }
}

class _AboutHeader extends StatelessWidget {
  const _AboutHeader({this.group, this.tagline});

  final GroupInfo? group;
  final String? tagline;

  @override
  Widget build(BuildContext context) {
    final String? intro = group?.intro;
    final String? leader = group?.leader;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: const BoxDecoration(
        borderRadius: AppRadius.card,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[Color(0xFF14322E), Color(0xFF2C6B3F)],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            group?.name ?? tr('小组'),
            style: const TextStyle(
              fontSize: 24,
              height: 1.2,
              fontWeight: FontWeight.w700,
              color: Colors.white,
            ),
          ),
          if (intro != null) ...<Widget>[
            const SizedBox(height: 7),
            Text(
              intro,
              style: const TextStyle(
                fontSize: 13.5,
                height: 1.55,
                color: Color(0xFFCFD6CF),
              ),
            ),
          ],
          if (tagline != null) ...<Widget>[
            const SizedBox(height: 7),
            Text(
              tagline!,
              style: const TextStyle(
                fontSize: 12.5,
                height: 1.55,
                color: Color(0xFFCFD6CF),
              ),
            ),
          ],
          if (leader != null) ...<Widget>[
            const SizedBox(height: 12),
            Row(
              children: <Widget>[
                const Icon(
                  Icons.person_outline,
                  size: 16,
                  color: Color(0xFFCFD6CF),
                ),
                const SizedBox(width: 6),
                Text(
                  tr('组织：$leader', 'Organizer: $leader'),
                  style: const TextStyle(
                    fontSize: 13,
                    color: Color(0xFFCFD6CF),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _SpeakerTile extends StatelessWidget {
  const _SpeakerTile({required this.speaker});

  final SpeakerInfo speaker;

  @override
  Widget build(BuildContext context) {
    // role / focus 偶尔会带上后台的英文称谓，统一转成中文再显示
    final List<String> meta = <String>[
      if (speaker.role != null) genderLabel(speaker.role),
      if (speaker.focus != null) genderLabel(speaker.focus),
    ]..removeWhere((String text) => text.isEmpty);
    return Material(
      color: context.colors.surface,
      borderRadius: AppRadius.card,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        borderRadius: AppRadius.card,
        onTap: () {
          Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (BuildContext _) => SpeakerPage(speakerId: speaker.id),
            ),
          );
        },
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 10, 12),
          child: Row(
            children: <Widget>[
              SpeakerAvatar(
                name: speaker.name,
                imageUrl: speaker.imageUrl,
                size: 50,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      speaker.name,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (meta.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 3),
                      Text(
                        meta.join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: context.colors.textSecondary,
                        ),
                      ),
                    ],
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
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: AppRadius.card,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            title,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }
}

class _LeaderRow extends StatelessWidget {
  const _LeaderRow({required this.leader});

  final GroupLeader leader;

  @override
  Widget build(BuildContext context) {
    final String name = leader.name ?? tr('同工');
    final String? role = leader.role;
    final String? note = leader.note;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SpeakerAvatar(name: name, size: 40),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Flexible(
                      child: Text(
                        name,
                        style: const TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (role != null) ...<Widget>[
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          role,
                          style: TextStyle(
                            fontSize: 12,
                            color: context.colors.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                if (note != null) ...<Widget>[
                  const SizedBox(height: 3),
                  Text(
                    note,
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.55,
                      color: context.colors.textSecondary,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ContactRow extends StatelessWidget {
  const _ContactRow({
    required this.icon,
    required this.label,
    required this.value,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: AppRadius.cover,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 9),
          child: Row(
            children: <Widget>[
              Icon(icon, size: 19, color: context.colors.accent),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      label,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: context.colors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(value, style: const TextStyle(fontSize: 14)),
                  ],
                ),
              ),
              Icon(
                Icons.copy_rounded,
                size: 16,
                color: context.colors.textSecondary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
