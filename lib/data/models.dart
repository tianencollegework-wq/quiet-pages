// 后端接口对应的数据模型。字段名跟 JSON 一一对应，缺字段一律按 null / 空处理，
// 这样后台少填了什么，App 也不会崩。

import 'app_language.dart';

/// 后端存的是绝对时刻（UTC）。界面按手机所在时区显示：
/// 后台填的北京时间，在美国打开就自动变成当地时间，聚会不会变成凌晨。
DateTime? _date(Object? value) {
  if (value is! String || value.isEmpty) return null;
  return DateTime.tryParse(value)?.toLocal();
}

String? _text(Object? value) {
  if (value is! String) return null;
  final String trimmed = value.trim();
  return trimmed.isEmpty ? null : trimmed;
}

int _int(Object? value) {
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value) ?? 0;
  return 0;
}

List<int> _ids(Object? value) {
  if (value is! List) return const <int>[];
  return value
      .map(_int)
      .where((int id) => id > 0)
      .toSet()
      .toList(growable: false);
}

List<RelatedMeeting> _relatedMeetings(Object? value) {
  if (value is! List) return const <RelatedMeeting>[];
  return value
      .whereType<Map<String, dynamic>>()
      .map(RelatedMeeting.fromJson)
      .toList(growable: false);
}

Map<String, dynamic> _map(Object? value) =>
    value is Map<String, dynamic> ? value : const <String, dynamic>{};

/// 三家地图的地址可能不一样，后台按地图分开填。
enum MeetingMapApp { amap, baidu, google }

Map<String, String?> _navigationAddresses(Object? value) {
  final Map<String, dynamic> map = _map(value);
  return <String, String?>{
    for (final MeetingMapApp app in MeetingMapApp.values)
      app.name: _text(map[app.name]),
  };
}

/// 首页轮播的一项：图片和点击后跳的链接都由后台下发。
class HomeSlide {
  const HomeSlide({
    required this.id,
    this.imageUrl,
    this.videoUrl,
    this.linkUrl,
  });

  factory HomeSlide.fromJson(Map<String, dynamic> json) => HomeSlide(
    id: _int(json['id']),
    imageUrl: _text(json['imageUrl']),
    videoUrl: _text(json['videoUrl']),
    linkUrl: _text(json['linkUrl']),
  );

  final int id;
  final String? imageUrl;
  final String? videoUrl;
  final String? linkUrl;

  bool get hasVideo => videoUrl != null && videoUrl!.trim().isNotEmpty;
}

/// 聚会。
class MeetingInfo {
  const MeetingInfo({
    required this.id,
    required this.topic,
    this.scripture,
    this.leader,
    this.place,
    this.navigationAddress,
    this.navigationAddresses = const <String, String?>{},
    this.hasSeparateNavigationAddresses = false,
    this.relatedEventIds = const <int>[],
    this.relatedNoticeIds = const <int>[],
    this.coverUrl,
    this.startsAt,
    this.endsAt,
    this.mode = 'offline',
    this.repeatWeekly = false,
    this.weekday,
    this.startTime,
    this.endTime,
    this.onlineStatus = 'off',
    this.onlineUrl,
    this.onlineOpensAt,
    this.onlineNote,
  });

  factory MeetingInfo.fromJson(Map<String, dynamic> json) => MeetingInfo(
    id: _int(json['id']),
    topic: _text(json['topic']) ?? tr('聚会'),
    scripture: _text(json['scripture']),
    leader: _text(json['leader']),
    place: _text(json['place']),
    navigationAddress: _text(json['navigationAddress']),
    navigationAddresses: _navigationAddresses(json['navigationAddresses']),
    hasSeparateNavigationAddresses: json['navigationAddresses'] is Map,
    relatedEventIds: _ids(json['relatedEventIds']),
    relatedNoticeIds: _ids(json['relatedNoticeIds']),
    coverUrl: _text(json['coverUrl']),
    startsAt: _date(json['startsAt']),
    endsAt: _date(json['endsAt']),
    mode: _text(json['mode']) ?? 'offline',
    repeatWeekly: json['repeatWeekly'] == true || json['repeatWeekly'] == 1,
    weekday: json['weekday'] == null ? null : _int(json['weekday']),
    startTime: _text(json['startTime']),
    endTime: _text(json['endTime']),
    onlineStatus: _text(json['onlineStatus']) ?? 'off',
    onlineUrl: _text(json['onlineUrl']),
    onlineOpensAt: _date(json['onlineOpensAt']),
    onlineNote: _text(json['onlineNote']),
  );

  final int id;
  final String topic;
  final String? scripture;
  final String? leader;

  /// App 上显示给组员看的地点名称。
  final String? place;

  /// 老版本的单一导航地址，兼容旧接口和旧数据。
  final String? navigationAddress;

  /// 按高德 / 百度 / Google 分开的地址；哪家没填就不显示哪家。
  final Map<String, String?> navigationAddresses;

  /// 后端是否已经下发三家地址；老接口没有这个对象，才退回单一地址。
  final bool hasSeparateNavigationAddresses;

  /// 后台关联的课堂活动和通知；没有关联时为空。
  final List<int> relatedEventIds;
  final List<int> relatedNoticeIds;

  /// 首页「参加聚会」卡片的背景图，后台没传就是 null。
  final String? coverUrl;
  final DateTime? startsAt;
  final DateTime? endsAt;

  /// 'offline' 线下 / 'online' 线上 / 'hybrid' 线上线下同步进行
  final String mode;
  final bool repeatWeekly;
  final int? weekday;
  final String? startTime;
  final String? endTime;

  /// 'open' 可以进 / 'before' 还没到时间 / 'after' 已结束 / 'off' 没有线上部分
  final String onlineStatus;
  final String? onlineUrl;
  final DateTime? onlineOpensAt;
  final String? onlineNote;

  bool get canJoin => onlineStatus == 'open' && onlineUrl != null;

  /// 有线上部分（线上或线上线下同步进行）
  bool get isOnline => mode != 'offline';

  /// 有线下地址（线上聚会不显示地点）
  bool get hasPlace => mode != 'online' && place != null;

  /// 取某一家地图的导航地址；该家留空时不拿别家的地址顶替。
  String? navigationAddressFor(MeetingMapApp app) {
    if (mode == 'online') return null;
    final String? specific = _text(navigationAddresses[app.name]);
    if (specific != null) return specific;
    if (hasSeparateNavigationAddresses) return null;
    // 旧接口没有三家地址，退回单一导航地址 / 显示地点。
    return _text(navigationAddress ?? place);
  }

  bool get hasNavigation => MeetingMapApp.values.any(
    (MeetingMapApp app) => navigationAddressFor(app) != null,
  );

  String get modeLabel {
    if (mode == 'online') return tr('线上');
    if (mode == 'hybrid') return tr('线上线下同步进行');
    return tr('线下');
  }
}

/// 首页用的公告摘要。
class AnnouncementBrief {
  const AnnouncementBrief({
    required this.id,
    required this.title,
    this.summary,
    this.date,
    this.coverUrl,
  });

  factory AnnouncementBrief.fromJson(Map<String, dynamic> json) =>
      AnnouncementBrief(
        id: _int(json['id']),
        title: _text(json['title']) ?? tr('公告'),
        summary: _text(json['summary']),
        date: _date(json['date']),
        coverUrl: _text(json['coverUrl']),
      );

  final int id;
  final String title;
  final String? summary;
  final DateTime? date;
  final String? coverUrl;
}

/// 首页轮播下面的一张卡片。后台决定卡片类型、内容和顺序。
class HomeCard {
  const HomeCard({
    required this.id,
    required this.kind,
    this.title,
    this.coverUrl,
    this.videoUrl,
    this.shareEnabled = false,
    this.meeting,
    this.announcement,
  });

  factory HomeCard.fromJson(Map<String, dynamic> json) => HomeCard(
    id: _int(json['id']),
    kind: _text(json['kind']) ?? 'meeting',
    title: _text(json['title']),
    coverUrl: _text(json['coverUrl']),
    videoUrl: _text(json['videoUrl']),
    shareEnabled: json['shareEnabled'] == true || json['shareEnabled'] == 1,
    meeting: json['meeting'] == null
        ? null
        : MeetingInfo.fromJson(_map(json['meeting'])),
    announcement: json['announcement'] == null
        ? null
        : AnnouncementBrief.fromJson(_map(json['announcement'])),
  );

  final int id;

  /// 'meeting' 参加聚会 / 'announcement' 本周公告 / 'video' 视频
  final String kind;
  final String? title;
  final String? coverUrl;
  final String? videoUrl;

  /// 这张视频卡片是否单独允许外部分享；还要看 HomeData.shareEnabled 总开关。
  final bool shareEnabled;
  final MeetingInfo? meeting;
  final AnnouncementBrief? announcement;

  bool get hasVideo => videoUrl != null && videoUrl!.trim().isNotEmpty;

  String get displayTitle {
    final String? custom = title?.trim();
    if (custom != null && custom.isNotEmpty) return custom;
    if (kind == 'announcement') return announcement?.title ?? tr('公告');
    if (kind == 'video') return tr('视频');
    return tr('参加聚会');
  }
}

/// 开屏提醒：打开 App 时弹一次的卡片。
/// 目标类型由后台决定，App 只负责跳转；一条提醒只关联一个目标。
class AppPopup {
  const AppPopup({
    required this.id,
    required this.title,
    this.body,
    this.imageUrl,
    this.buttonLabel,
    this.targetKind = 'none',
    this.targetId,
    this.targetUrl,
    this.endsAt,
    this.maxShows = 5,
  });

  factory AppPopup.fromJson(Map<String, dynamic> json) => AppPopup(
    id: _int(json['id']),
    title: _text(json['title']) ?? '',
    body: _text(json['body']),
    imageUrl: _text(json['imageUrl']),
    buttonLabel: _text(json['buttonLabel']),
    targetKind: _text(json['targetKind']) ?? 'none',
    targetId: json['targetId'] == null ? null : _int(json['targetId']),
    targetUrl: _text(json['targetUrl']),
    endsAt: _date(json['endsAt']),
    maxShows: json['maxShows'] == null ? 5 : _int(json['maxShows']),
  );

  final int id;
  final String title;
  final String? body;
  final String? imageUrl;
  final String? buttonLabel;

  /// 'event' / 'notice' / 'quiz' / 'homework' / 'announcement' /
  /// 'meeting' / 'url' / 'none'
  final String targetKind;
  final int? targetId;
  final String? targetUrl;
  final DateTime? endsAt;

  /// 0 = 不限
  final int maxShows;

  bool get jumps => targetKind != 'none';
}

/// 首页签到台横幅：这台手机现在能核验的一场活动。
class StaffEventBrief {
  const StaffEventBrief({
    required this.id,
    required this.title,
    this.startsAt,
    this.endsAt,
    this.allowGuests = false,
  });

  factory StaffEventBrief.fromJson(Map<String, dynamic> json) =>
      StaffEventBrief(
        id: _int(json['id']),
        title: _text(json['title']) ?? tr('活动'),
        startsAt: _date(json['startsAt']),
        endsAt: _date(json['endsAt']),
        allowGuests: json['allowGuests'] == true,
      );

  final int id;
  final String title;
  final DateTime? startsAt;
  final DateTime? endsAt;
  final bool allowGuests;
}

/// 首页「我的入场券」：最近一场报上名、还没结束的活动。
class MyTicket {
  const MyTicket({
    required this.eventId,
    required this.title,
    this.startsAt,
    this.endsAt,
    this.place,
    this.status = 'scheduled',
    this.ticketCode,
    this.people = 1,
    this.checkedInAt,
    this.checkedInBy,
  });

  factory MyTicket.fromJson(Map<String, dynamic> json) => MyTicket(
    eventId: (json['eventId'] as num?)?.toInt() ?? 0,
    title: _text(json['title']) ?? '',
    startsAt: _date(json['startsAt']),
    endsAt: _date(json['endsAt']),
    place: _text(json['place']),
    status: _text(json['status']) ?? 'scheduled',
    ticketCode: _text(json['ticketCode']),
    people: (json['people'] as num?)?.toInt() ?? 1,
    checkedInAt: _date(json['checkedInAt']),
    checkedInBy: _text(json['checkedInBy']),
  );

  final int eventId;
  final String title;
  final DateTime? startsAt;
  final DateTime? endsAt;
  final String? place;
  final String status;
  final String? ticketCode;

  /// 延期后旧时间还在，首页要标出来，别让人按旧时间跑一趟。
  bool get isPostponed => status == 'postponed';

  /// 这张票一共几个人（含同行）。
  final int people;
  final DateTime? checkedInAt;

  /// self=本人自助登记；staff/admin=已核验。
  final String? checkedInBy;

  bool get isVerified => checkedInAt != null && checkedInBy != 'self';
}

class HomeData {
  const HomeData({
    this.slides = const <HomeSlide>[],
    this.cards = const <HomeCard>[],
    this.meeting,
    this.announcement,
    this.popup,
    this.ticket,
    this.staffEvents = const <StaffEventBrief>[],
    this.shareEnabled = false,
    this.carouselVisible = true,
    this.carouselPosition = 'top',
  });

  factory HomeData.fromJson(Map<String, dynamic> json) => HomeData(
    slides: (json['slides'] as List<dynamic>? ?? <dynamic>[])
        .map((dynamic item) => HomeSlide.fromJson(_map(item)))
        .toList(growable: false),
    cards: (json['cards'] as List<dynamic>? ?? <dynamic>[])
        .map((dynamic item) => HomeCard.fromJson(_map(item)))
        .where(
          (HomeCard card) =>
              card.meeting != null ||
              card.announcement != null ||
              card.hasVideo,
        )
        .toList(growable: false),
    meeting: json['meeting'] == null
        ? null
        : MeetingInfo.fromJson(_map(json['meeting'])),
    announcement: json['announcement'] == null
        ? null
        : AnnouncementBrief.fromJson(_map(json['announcement'])),
    popup: json['popup'] == null
        ? null
        : AppPopup.fromJson(_map(json['popup'])),
    ticket: json['ticket'] == null
        ? null
        : MyTicket.fromJson(_map(json['ticket'])),
    staffEvents: (json['staffEvents'] as List<dynamic>? ?? <dynamic>[])
        .whereType<Map<String, dynamic>>()
        .map(StaffEventBrief.fromJson)
        .toList(growable: false),
    shareEnabled: json['shareEnabled'] == true || json['shareEnabled'] == 1,
    carouselVisible: json['carouselVisible'] == null
        ? true
        : json['carouselVisible'] == true || json['carouselVisible'] == 1,
    carouselPosition: _text(json['carouselPosition']) ?? 'top',
  );

  final List<HomeSlide> slides;
  final List<HomeCard> cards;
  final MeetingInfo? meeting;
  final AnnouncementBrief? announcement;
  final AppPopup? popup;

  /// 已经报名、还没结束的最近一场活动；首页用来直接进入场券。
  final MyTicket? ticket;

  /// 这台手机有签到权限的活动，最近的排前面；没有就是空列表。
  final List<StaffEventBrief> staffEvents;
  final bool shareEnabled;

  /// 后台关闭轮播时，后端会把 slides 清空；这个字段让新版本也能明确判断。
  final bool carouselVisible;

  /// 'top' / 'bottom' / 'after:<首页卡片 id>'
  final String carouselPosition;

  bool get isEmpty =>
      slides.isEmpty &&
      cards.isEmpty &&
      meeting == null &&
      announcement == null;
}

/// 公告详情：正文按空行拆成段落，由后端拆好。
class AnnouncementDetail {
  const AnnouncementDetail({
    required this.id,
    required this.title,
    this.summary,
    this.date,
    this.coverUrl,
    this.paragraphs = const <String>[],
  });

  factory AnnouncementDetail.fromJson(Map<String, dynamic> json) =>
      AnnouncementDetail(
        id: _int(json['id']),
        title: _text(json['title']) ?? tr('公告'),
        summary: _text(json['summary']),
        date: _date(json['date']),
        coverUrl: _text(json['coverUrl']),
        paragraphs: (json['paragraphs'] as List<dynamic>? ?? <dynamic>[])
            .whereType<String>()
            .toList(growable: false),
      );

  final int id;
  final String title;
  final String? summary;
  final DateTime? date;
  final String? coverUrl;
  final List<String> paragraphs;
}

class SeriesInfo {
  const SeriesInfo({
    required this.id,
    required this.title,
    this.subtitle,
    this.mark,
    this.coverUrl,
    this.category = 'sermon',
    this.episodeCount = 0,
  });

  factory SeriesInfo.fromJson(Map<String, dynamic> json) => SeriesInfo(
    id: _int(json['id']),
    title: _text(json['title']) ?? tr('系列'),
    subtitle: _text(json['subtitle']),
    mark: _text(json['mark']),
    coverUrl: _text(json['coverUrl']),
    category: _text(json['category']) ?? 'sermon',
    episodeCount: _int(json['episodeCount']),
  );

  final int id;
  final String title;
  final String? subtitle;
  final String? mark;
  final String? coverUrl;

  /// 'sermon' 普通 / 'study' 特别 / 'rolcc' 生命河
  final String category;
  final int episodeCount;

  /// 没有封面字就用标题第一个字顶上。
  String get displayMark {
    final String? custom = mark;
    if (custom != null) return custom;
    return title.isEmpty ? '·' : title.substring(0, 1);
  }
}

class EpisodeInfo {
  const EpisodeInfo({
    required this.id,
    required this.title,
    this.seriesId,
    this.seriesTitle,
    this.seriesCoverUrl,
    this.episodeNo,
    this.speaker,
    this.speakerId,
    this.duration,
    this.summary,
    this.scripture,
    this.mediaType = 'none',
    this.mediaUrl,
    this.resourceUrl,
    this.coverUrl,
    this.publishedAt,
  });

  factory EpisodeInfo.fromJson(Map<String, dynamic> json) => EpisodeInfo(
    id: _int(json['id']),
    title: _text(json['title']) ?? tr('这一讲'),
    seriesId: json['seriesId'] == null ? null : _int(json['seriesId']),
    seriesTitle: _text(json['seriesTitle']),
    seriesCoverUrl: _text(json['seriesCoverUrl']),
    episodeNo: json['episodeNo'] == null ? null : _int(json['episodeNo']),
    speaker: _text(json['speaker']),
    speakerId: json['speakerId'] == null ? null : _int(json['speakerId']),
    duration: _text(json['duration']),
    summary: _text(json['summary']),
    scripture: _text(json['scripture']),
    mediaType: _text(json['mediaType']) ?? 'none',
    mediaUrl: _text(json['mediaUrl']),
    resourceUrl: _text(json['resourceUrl']),
    coverUrl: _text(json['coverUrl']),
    publishedAt: _date(json['publishedAt']),
  );

  final int id;
  final String title;
  final int? seriesId;
  final String? seriesTitle;

  /// 所属系列的封面，单集详情页顶部用它
  final String? seriesCoverUrl;
  final int? episodeNo;
  final String? speaker;

  /// 后台有这位讲员的公开资料时才有 id，单集页的讲员名可以点进去。
  final int? speakerId;
  final String? duration;
  final String? summary;

  /// 这一讲引用的经文（可选），详情页可以一键跳到读经页。
  final String? scripture;

  /// 'none' / 'youtube' / 'video' / 'audio'
  final String mediaType;
  final String? mediaUrl;

  /// 本讲资料（PPT / 讲义等网页），后台填了才显示
  final String? resourceUrl;

  /// 单集自己的缩略封面，没有就退回占位字
  final String? coverUrl;

  /// 详情页顶部卡片：优先系列封面，再退单集封面，都没有就是渐变底
  String? get headerImageUrl {
    final String? series = seriesCoverUrl?.trim();
    if (series != null && series.isNotEmpty) return series;
    final String? own = coverUrl?.trim();
    if (own != null && own.isNotEmpty) return own;
    return null;
  }

  final DateTime? publishedAt;

  bool get hasMedia => mediaUrl != null && mediaType != 'none';

  /// 资料链接：后台可能只填了 www.xxx.com，这里补上 https://
  String? get resourceLink {
    final String? raw = resourceUrl?.trim();
    if (raw == null || raw.isEmpty) return null;
    if (raw.startsWith('http://') || raw.startsWith('https://')) return raw;
    return 'https://$raw';
  }

  String get displayMark {
    final int? number = episodeNo;
    return number == null ? '·' : '$number';
  }

  /// 播放按钮上的字；没有音视频返回 null。
  String? get mediaLabel {
    if (!hasMedia) return null;
    switch (mediaType) {
      case 'youtube':
        return tr('在 YouTube 打开');
      case 'video':
        return tr('播放视频');
      case 'audio':
        return tr('播放音频');
      default:
        return null;
    }
  }
}

class SeriesDetail {
  const SeriesDetail({
    required this.series,
    this.episodes = const <EpisodeInfo>[],
    this.total = 0,
    this.hasMore = false,
  });

  factory SeriesDetail.fromJson(Map<String, dynamic> json) {
    final List<EpisodeInfo> episodes =
        (json['episodes'] as List<dynamic>? ?? <dynamic>[])
            .map((dynamic item) => EpisodeInfo.fromJson(_map(item)))
            .toList(growable: false);
    // episodeTotal 是整季的条数，episodes 只是当前这一页
    final int total = json['episodeTotal'] is num
        ? _int(json['episodeTotal'])
        : episodes.length;
    return SeriesDetail(
      series: SeriesInfo(
        id: _int(json['id']),
        title: _text(json['title']) ?? tr('系列'),
        subtitle: _text(json['subtitle']),
        mark: _text(json['mark']),
        coverUrl: _text(json['coverUrl']),
        category: _text(json['category']) ?? 'sermon',
        episodeCount: total,
      ),
      episodes: episodes,
      total: total,
      hasMore: json['hasMore'] == true,
    );
  }

  final SeriesInfo series;
  final List<EpisodeInfo> episodes;

  /// 这个系列一共有多少讲（不是当前这一页的条数）
  final int total;
  final bool hasMore;
}

class PrayerInfo {
  const PrayerInfo({
    required this.id,
    required this.author,
    required this.content,
    this.createdAt,
  });

  factory PrayerInfo.fromJson(Map<String, dynamic> json) => PrayerInfo(
    id: _int(json['id']),
    author: _text(json['author']) ?? tr('匿名'),
    content: _text(json['content']) ?? '',
    createdAt: _date(json['createdAt']),
  );

  final int id;
  final String author;
  final String content;
  final DateTime? createdAt;
}

class GroupInfo {
  const GroupInfo({required this.name, this.intro, this.leader});

  factory GroupInfo.fromJson(Map<String, dynamic> json) => GroupInfo(
    name: _text(json['name']) ?? tr('小组'),
    intro: _text(json['intro']),
    leader: _text(json['leader']),
  );

  final String name;
  final String? intro;
  final String? leader;
}

/// 年度主题：后台没配内容时后端返回 null，整块不显示。
class AnnualTheme {
  const AnnualTheme({
    this.year,
    this.zh,
    this.en,
    this.verse,
    this.note,
    this.imageUrl,
  });

  factory AnnualTheme.fromJson(Map<String, dynamic> json) => AnnualTheme(
    year: _text(json['year']),
    zh: _text(json['zh']),
    en: _text(json['en']),
    verse: _text(json['verse']),
    note: _text(json['note']),
    imageUrl: _text(json['imageUrl']),
  );

  final String? year;
  final String? zh;
  final String? en;
  final String? verse;
  final String? note;
  final String? imageUrl;

  String get displayYear => year ?? '${DateTime.now().year}';

  String get displayTitle => zh ?? en ?? tr('年度主题');

  /// 小组页那一行字：2026 · 向下扎根，向上结果
  String get displayLine => '$displayYear · $displayTitle';
}

class GroupLeader {
  const GroupLeader({this.name, this.role, this.note});

  factory GroupLeader.fromJson(Map<String, dynamic> json) => GroupLeader(
    name: _text(json['name']),
    role: _text(json['role']),
    note: _text(json['note']),
  );

  final String? name;
  final String? role;
  final String? note;
}

/// 「关于小组」里的简介、信仰告白、同工和联系方式。
class GroupProfile {
  const GroupProfile({
    this.tagline,
    this.aboutMd,
    this.beliefsMd,
    this.leaders = const <GroupLeader>[],
    this.contactEmail,
    this.contactWechat,
  });

  factory GroupProfile.fromJson(Map<String, dynamic> json) => GroupProfile(
    tagline: _text(json['tagline']),
    aboutMd: _text(json['aboutMd']),
    beliefsMd: _text(json['beliefsMd']),
    leaders: (json['leaders'] as List<dynamic>? ?? <dynamic>[])
        .map((dynamic item) => GroupLeader.fromJson(_map(item)))
        .toList(growable: false),
    contactEmail: _text(json['contactEmail']),
    contactWechat: _text(json['contactWechat']),
  );

  final String? tagline;
  final String? aboutMd;
  final String? beliefsMd;
  final List<GroupLeader> leaders;
  final String? contactEmail;
  final String? contactWechat;

  bool get isEmpty =>
      tagline == null &&
      aboutMd == null &&
      beliefsMd == null &&
      leaders.isEmpty &&
      contactEmail == null &&
      contactWechat == null;
}

/// 后台的性别/称谓存的是 brother / sister 这种英文枚举，页面上只显示中文。
String genderLabel(String? value) {
  final String text = value?.trim() ?? '';
  if (text.isEmpty) return '';
  switch (text.toLowerCase()) {
    case 'brother':
    case 'male':
      return tr('弟兄', 'Brother');
    case 'sister':
    case 'female':
      return tr('姊妹', 'Sister');
  }
  return text;
}

/// 讲员。列表只带姓名/身份/领域/照片，详情才带简介、课程、背景和单集。
class SpeakerInfo {
  const SpeakerInfo({
    required this.id,
    required this.name,
    this.gender,
    this.role,
    this.focus,
    this.bio,
    this.courses,
    this.background,
    this.imageUrl,
    this.episodes = const <EpisodeInfo>[],
    this.total = 0,
    this.hasMore = false,
  });

  factory SpeakerInfo.fromJson(Map<String, dynamic> json) {
    final List<EpisodeInfo> episodes =
        (json['episodes'] as List<dynamic>? ?? <dynamic>[])
            .map((dynamic item) => EpisodeInfo.fromJson(_map(item)))
            .toList(growable: false);
    return SpeakerInfo(
      id: _int(json['id']),
      name: _text(json['name']) ?? tr('讲员'),
      gender: _text(json['gender']),
      role: _text(json['role']),
      focus: _text(json['focus']),
      bio: _text(json['bio']),
      courses: _text(json['courses']),
      background: _text(json['background']),
      imageUrl: _text(json['imageUrl']),
      episodes: episodes,
      // episodeTotal 是 TA 讲过的总集数，episodes 只是当前这一页
      total: json['episodeTotal'] is num
          ? _int(json['episodeTotal'])
          : episodes.length,
      hasMore: json['hasMore'] == true,
    );
  }

  final int id;
  final String name;
  final String? gender;
  final String? role;
  final String? focus;
  final String? bio;
  final String? courses;
  final String? background;
  final String? imageUrl;
  final List<EpisodeInfo> episodes;

  /// TA 讲过的总集数（不是当前这一页）
  final int total;
  final bool hasMore;
}

class GroupData {
  const GroupData({
    this.group,
    this.meeting,
    this.meetings = const <MeetingInfo>[],
    this.prayers = const <PrayerInfo>[],
    this.theme,
    this.speakers = const <SpeakerInfo>[],
    this.profile,
  });

  factory GroupData.fromJson(Map<String, dynamic> json) => GroupData(
    group: json['group'] == null
        ? null
        : GroupInfo.fromJson(_map(json['group'])),
    meeting: json['meeting'] == null
        ? null
        : MeetingInfo.fromJson(_map(json['meeting'])),
    meetings: (json['meetings'] as List<dynamic>? ?? <dynamic>[])
        .map((dynamic item) => MeetingInfo.fromJson(_map(item)))
        .toList(growable: false),
    prayers: (json['prayers'] as List<dynamic>? ?? <dynamic>[])
        .map((dynamic item) => PrayerInfo.fromJson(_map(item)))
        .toList(growable: false),
    theme: json['theme'] == null
        ? null
        : AnnualTheme.fromJson(_map(json['theme'])),
    speakers: (json['speakers'] as List<dynamic>? ?? <dynamic>[])
        .map((dynamic item) => SpeakerInfo.fromJson(_map(item)))
        .toList(growable: false),
    profile: json['profile'] == null
        ? null
        : GroupProfile.fromJson(_map(json['profile'])),
  );

  final GroupInfo? group;
  final MeetingInfo? meeting;
  final List<MeetingInfo> meetings;
  final List<PrayerInfo> prayers;
  final AnnualTheme? theme;
  final List<SpeakerInfo> speakers;
  final GroupProfile? profile;
}

/// 活动 / 通知详情里反向引用的聚会。
class RelatedMeeting {
  const RelatedMeeting({
    required this.id,
    required this.topic,
    this.place,
    this.mode = 'offline',
    this.startsAt,
    this.endsAt,
    this.repeatWeekly = false,
    this.weekday,
    this.startTime,
    this.endTime,
  });

  factory RelatedMeeting.fromJson(Map<String, dynamic> json) => RelatedMeeting(
    id: _int(json['id']),
    topic: _text(json['topic']) ?? tr('聚会'),
    place: _text(json['place']),
    mode: _text(json['mode']) ?? 'offline',
    startsAt: _date(json['startsAt']),
    endsAt: _date(json['endsAt']),
    repeatWeekly: json['repeatWeekly'] == true || json['repeatWeekly'] == 1,
    weekday: json['weekday'] == null ? null : _int(json['weekday']),
    startTime: _text(json['startTime']),
    endTime: _text(json['endTime']),
  );

  final int id;
  final String topic;
  final String? place;
  final String mode;
  final DateTime? startsAt;
  final DateTime? endsAt;
  final bool repeatWeekly;
  final int? weekday;
  final String? startTime;
  final String? endTime;

  bool get isOnline => mode != 'offline';
}

/// 通知资料：管理员上传的图片、外部链接或 PDF 附件。
class NoticeAsset {
  const NoticeAsset({
    required this.id,
    required this.kind,
    required this.url,
    this.title,
  });

  factory NoticeAsset.fromJson(Map<String, dynamic> json) => NoticeAsset(
    id: _int(json['id']),
    kind: _text(json['kind']) ?? 'image',
    title: _text(json['title']),
    url: _text(json['url']) ?? '',
  );

  final int id;
  final String kind;
  final String? title;
  final String url;

  bool get isImage => kind == 'image';
  bool get isLink => kind == 'link';
  bool get isFile => kind == 'file';
}

/// 课堂通知：和测验一起出现在课堂流里。
class ClassNotice {
  const ClassNotice({
    required this.id,
    required this.title,
    this.body = '',
    this.publishedAt,
    this.expiresAt,
    this.relatedMeetings = const <RelatedMeeting>[],
    this.assets = const <NoticeAsset>[],
  });

  factory ClassNotice.fromJson(Map<String, dynamic> json) => ClassNotice(
    id: _int(json['id']),
    title: _text(json['title']) ?? tr('通知'),
    body: _text(json['body']) ?? '',
    publishedAt: _date(json['publishedAt']),
    expiresAt: _date(json['expiresAt']),
    relatedMeetings: _relatedMeetings(json['relatedMeetings']),
    assets: (json['assets'] as List<dynamic>? ?? <dynamic>[])
        .whereType<Map<String, dynamic>>()
        .map(NoticeAsset.fromJson)
        .toList(growable: false),
  );

  final int id;
  final String title;
  final String body;
  final DateTime? publishedAt;
  final DateTime? expiresAt;
  final List<RelatedMeeting> relatedMeetings;
  final List<NoticeAsset> assets;

  List<NoticeAsset> get images =>
      assets.where((NoticeAsset asset) => asset.isImage).toList(growable: false);
  List<NoticeAsset> get links =>
      assets.where((NoticeAsset asset) => asset.isLink).toList(growable: false);
  List<NoticeAsset> get files =>
      assets.where((NoticeAsset asset) => asset.isFile).toList(growable: false);
}

/// 课堂流的一页：测验、作业、通知、活动混排。
/// 后端给出下一页游标，不需要一次取全部内容。
class ClassFeedPage {
  const ClassFeedPage({
    this.items = const <ClassFeedEntry>[],
    this.nextCursor,
    this.counts = const <String, int>{},
  });

  factory ClassFeedPage.fromJson(Map<String, dynamic> json) {
    final List<ClassFeedEntry> items = <ClassFeedEntry>[];
    final Object? rawItems = json['items'];
    if (rawItems is List) {
      for (final Object? raw in rawItems) {
        if (raw is! Map) continue;
        final ClassFeedEntry? entry = ClassFeedEntry.fromJson(_map(raw));
        if (entry != null) items.add(entry);
      }
    }
    final Map<String, int> counts = <String, int>{};
    final Object? rawCounts = json['counts'];
    if (rawCounts is Map) {
      rawCounts.forEach((Object? key, Object? value) {
        if (key is String) counts[key] = _int(value);
      });
    }
    final Object? cursor = json['nextCursor'];
    return ClassFeedPage(
      items: items,
      nextCursor: cursor is String && cursor.isNotEmpty ? cursor : null,
      counts: counts,
    );
  }

  final List<ClassFeedEntry> items;

  /// null 表示已经到底了。
  final String? nextCursor;

  /// 每类内容的已发布总数：quiz / homework / notice / event。
  final Map<String, int> counts;

  bool get hasMore => nextCursor != null;
}

/// 课堂流里的一项。四类内容共用一个游标，所以带上类型。
class ClassFeedEntry {
  const ClassFeedEntry.quiz(this.quiz, {this.pinned = false})
    : notice = null,
      homework = null,
      event = null;
  const ClassFeedEntry.notice(this.notice, {this.pinned = false})
    : quiz = null,
      homework = null,
      event = null;
  const ClassFeedEntry.homework(this.homework, {this.pinned = false})
    : quiz = null,
      notice = null,
      event = null;
  const ClassFeedEntry.event(this.event, {this.pinned = false})
    : quiz = null,
      notice = null,
      homework = null;

  static ClassFeedEntry? fromJson(Map<String, dynamic> json) {
    final Map<String, dynamic> item = _map(json['item']);
    final bool pinned = json['pinned'] == true || json['pinned'] == 1;
    switch (_text(json['kind'])) {
      case 'quiz':
        return ClassFeedEntry.quiz(QuizSummary.fromJson(item), pinned: pinned);
      case 'notice':
        return ClassFeedEntry.notice(
          ClassNotice.fromJson(item),
          pinned: pinned,
        );
      case 'homework':
        return ClassFeedEntry.homework(
          HomeworkSummary.fromJson(item),
          pinned: pinned,
        );
      case 'event':
        return ClassFeedEntry.event(
          ClassEventSummary.fromJson(item),
          pinned: pinned,
        );
    }
    return null;
  }

  final QuizSummary? quiz;
  final ClassNotice? notice;
  final HomeworkSummary? homework;
  final ClassEventSummary? event;

  /// 后台手动置顶的内容，会排在课堂流最前面。
  final bool pinned;

  /// 翻页去重用：上一页末尾的内容可能被新发布的内容挤到下一页。
  String get key => quiz != null
      ? 'quiz-${quiz!.id}'
      : notice != null
      ? 'notice-${notice!.id}'
      : homework != null
      ? 'homework-${homework!.id}'
      : 'event-${event!.id}';

  DateTime get time =>
      quiz?.publishedAt ??
      notice?.publishedAt ??
      homework?.publishedAt ??
      event?.startsAt ??
      event?.publishedAt ??
      DateTime.fromMillisecondsSinceEpoch(0);
}

/// 课堂作业的摘要：课堂流里用，带这台手机的提交状态。
class HomeworkSummary {
  const HomeworkSummary({
    required this.id,
    required this.title,
    this.description,
    this.dueAt,
    this.publishedAt,
    this.questionCount = 0,
    this.myStatus = 'none',
    this.mySubmittedAt,
  });

  factory HomeworkSummary.fromJson(Map<String, dynamic> json) =>
      HomeworkSummary(
        id: _int(json['id']),
        title: _text(json['title']) ?? tr('作业'),
        description: _text(json['description']),
        dueAt: _date(json['dueAt']),
        publishedAt: _date(json['publishedAt']),
        questionCount: _int(json['questionCount']),
        myStatus: _text(json['myStatus']) ?? 'none',
        mySubmittedAt: _date(json['mySubmittedAt']),
      );

  final int id;
  final String title;
  final String? description;
  final DateTime? dueAt;
  final DateTime? publishedAt;
  final int questionCount;

  /// none / submitted / graded / returned
  final String myStatus;
  final DateTime? mySubmittedAt;

  bool get isSubmitted => myStatus == 'submitted';
  bool get isGraded => myStatus == 'graded';
  bool get isReturned => myStatus == 'returned';
  bool get isOverdue {
    final DateTime? due = dueAt;
    return due != null && DateTime.now().isAfter(due);
  }

  String get statusLabel {
    if (isGraded) return tr('已批改');
    if (isReturned) return tr('已发回修正');
    if (isSubmitted) return tr('已提交，待批改');
    if (isOverdue) return tr('已截止');
    return tr('未提交');
  }
}

/// 课堂活动：营会、聚餐、洗礼这类要报名的活动。
/// 名额按人头算（本人 + 同行人），满了进候补。
class ClassEventSummary {
  const ClassEventSummary({
    required this.id,
    required this.title,
    this.kind = 'activity',
    this.description,
    this.startsAt,
    this.endsAt,
    this.place,
    this.navigationAddress,
    this.status = 'normal',
    this.statusNote,
    this.fee,
    this.contact,
    this.signupDeadline,
    this.signupOpensAt,
    this.signupNotOpenYet = false,
    this.publishedAt,
    this.capacity = 0,
    this.goingPeople = 0,
    this.waitlistCount = 0,
    this.allowGuests = true,
    this.askContact = false,
    this.rosterPublic = false,
    this.deadlinePassed = false,
    this.full = false,
    this.signupOpen = true,
    this.checkinEnabled = false,
    this.staffRequired = false,
    this.checkinOpen = false,
    this.checkinOpensAt,
    this.checkinClosesAt,
    this.myStatus = 'none',
    this.mySignedAt,
    this.staffCheckin = false,
  });

  factory ClassEventSummary.fromJson(Map<String, dynamic> json) =>
      ClassEventSummary(
        id: _int(json['id']),
        title: _text(json['title']) ?? tr('活动'),
        kind: _text(json['kind']) ?? 'activity',
        description: _text(json['description']),
        startsAt: _date(json['startsAt']),
        endsAt: _date(json['endsAt']),
        place: _text(json['place']),
        navigationAddress: _text(json['navigationAddress']),
        status: _text(json['status']) ?? 'normal',
        statusNote: _text(json['statusNote']),
        fee: _text(json['fee']),
        contact: _text(json['contact']),
        signupDeadline: _date(json['signupDeadline']),
        signupOpensAt: _date(json['signupOpensAt']),
        signupNotOpenYet: json['signupNotOpenYet'] == true,
        publishedAt: _date(json['publishedAt']),
        capacity: _int(json['capacity']),
        goingPeople: _int(json['goingPeople']),
        waitlistCount: _int(json['waitlistCount']),
        allowGuests: json['allowGuests'] != false,
        askContact: json['askContact'] == true,
        rosterPublic: json['rosterPublic'] == true,
        deadlinePassed: json['deadlinePassed'] == true,
        full: json['full'] == true,
        signupOpen: json['signupOpen'] != false,
        checkinEnabled: json['checkinEnabled'] == true,
        staffRequired: json['staffRequired'] == true,
        checkinOpen: json['checkinOpen'] == true,
        checkinOpensAt: _date(json['checkinOpensAt']),
        checkinClosesAt: _date(json['checkinClosesAt']),
        myStatus: _text(json['myStatus']) ?? 'none',
        mySignedAt: _date(json['mySignedAt']),
        staffCheckin: json['staffCheckin'] == true,
      );

  final int id;
  final String title;
  final String kind;
  final String? description;
  final DateTime? startsAt;
  final DateTime? endsAt;
  final String? place;
  final String? navigationAddress;

  /// normal / cancelled / postponed
  final String status;
  final String? statusNote;
  final String? fee;
  final String? contact;
  final DateTime? signupDeadline;

  /// 报名开放时间；留空表示发布后立即可以报名。
  final DateTime? signupOpensAt;

  /// 服务端判断的「还没到开放时间」；不要用手机时间自己算。
  final bool signupNotOpenYet;
  final DateTime? publishedAt;
  final int capacity;
  final int goingPeople;
  final int waitlistCount;
  final bool allowGuests;
  final bool askContact;
  final bool rosterPublic;
  final bool deadlinePassed;
  final bool full;
  final bool signupOpen;
  final bool checkinEnabled;

  /// 必须由签到员核验：App 不提供自助签到，票是唯一凭证。
  final bool staffRequired;
  final bool checkinOpen;
  final DateTime? checkinOpensAt;
  final DateTime? checkinClosesAt;

  /// none / going / waitlist
  final String myStatus;
  final DateTime? mySignedAt;

  /// 这台手机在这场比赛里有签到权限；课堂卡片上可以直接进签到台。
  final bool staffCheckin;

  bool get isCamp => kind == 'camp';
  String get kindLabel => isCamp ? tr('营会', 'Camp') : tr('活动', 'Event');
  bool get isCancelled => status == 'cancelled';
  bool get isPostponed => status == 'postponed';
  String get navigationText =>
      (navigationAddress ?? '').trim().isNotEmpty
      ? navigationAddress!.trim()
      : (place ?? '').trim();

  bool get iAmGoing => myStatus == 'going';
  bool get iAmWaiting => myStatus == 'waitlist';

  /// 活动本身是否已经结束：填了结束时间就用它，没填按开始后 3 小时。
  /// 和后台的签到台判定保持一致——没填结束时间不等于一开始就算结束。
  bool get hasEnded {
    final DateTime? end =
        endsAt ?? startsAt?.add(const Duration(hours: 3));
    return end != null && !DateTime.now().isBefore(end);
  }

  String get endedLabel => isCamp ? tr('营会已结束') : tr('活动已结束');

  String get endedBanner =>
      isCamp ? tr('营会已经结束了，报名和修改都已关闭。') : tr('活动已经结束了，报名和修改都已关闭。');

  String get peopleLabel => capacity > 0
      ? tr('$goingPeople/$capacity 人', '$goingPeople/$capacity people')
      : tr('$goingPeople 人已报名', '$goingPeople signed up');

  /// 已结束的活动优先显示「已结束」，不再只显示「报名已截止」。
  String get statusLabel {
    if (isCancelled) return tr('活动已取消', 'Cancelled');
    if (isPostponed) return tr('活动已延期', 'Postponed');
    if (hasEnded) return endedLabel;
    if (iAmGoing) return tr('已报名');
    if (iAmWaiting) return tr('候补中');
    if (deadlinePassed) return tr('报名已截止');
    if (signupNotOpenYet) return tr('报名未开放', 'Sign-up not open');
    if (full) return tr('名额已满');
    return tr('可报名');
  }
}

/// 活动名单里的一个人（只公开名字和同行人，不含联系方式）。
class EventRosterEntry {
  const EventRosterEntry({required this.name, this.guests = const <String>[]});

  factory EventRosterEntry.fromJson(Map<String, dynamic> json) =>
      EventRosterEntry(
        name: _text(json['name']) ?? '',
        guests: (json['guests'] as List<dynamic>? ?? <dynamic>[])
            .whereType<String>()
            .toList(growable: false),
      );

  final String name;
  final List<String> guests;
}

/// 这台手机在这场活动里的报名。
class EventSignup {
  const EventSignup({
    required this.id,
    required this.name,
    this.contact,
    this.note,
    this.guests = const <String>[],
    this.ticketCode = '',
    this.status = 'going',
    this.checkedInAt,
    this.checkedInBy,
    this.createdAt,
    this.canEdit = false,
    this.canCancel = false,
  });

  factory EventSignup.fromJson(Map<String, dynamic> json) => EventSignup(
    id: _int(json['id']),
    name: _text(json['name']) ?? '',
    contact: _text(json['contact']),
    note: _text(json['note']),
    guests: (json['guests'] as List<dynamic>? ?? <dynamic>[])
        .whereType<String>()
        .toList(growable: false),
    ticketCode: _text(json['ticketCode']) ?? '',
    status: _text(json['status']) ?? 'going',
    checkedInAt: _date(json['checkedInAt']),
    checkedInBy: _text(json['checkedInBy']),
    createdAt: _date(json['createdAt']),
    canEdit: json['canEdit'] == true,
    canCancel: json['canCancel'] == true,
  );

  final int id;
  final String name;
  final String? contact;
  final String? note;
  final List<String> guests;

  /// 入场券票号，QJW-XXXX-XXXX；老报名在后台补号前可能为空。
  final String ticketCode;
  final String status;
  final DateTime? checkedInAt;

  /// self=本人自助登记，staff=签到员扫码，admin=后台补签；null 是旧数据。
  final String? checkedInBy;
  final DateTime? createdAt;
  final bool canEdit;
  final bool canCancel;

  bool get isWaiting => status == 'waitlist';

  /// 本人自助登记的到场，还没被签到员核验。
  bool get isSelfRegistered => checkedInAt != null && checkedInBy == 'self';

  /// 已经核验（签到员扫码或后台补签）；旧数据没有来源也算核验。
  bool get isVerified =>
      checkedInAt != null && checkedInBy != 'self';

  /// 一张票管一家人：报名人带上同行人。
  int get people => 1 + guests.length;
}

/// 活动资料：海报/时间表图片，或报名表、地图等外部链接。
class EventAsset {
  const EventAsset({
    required this.id,
    required this.kind,
    required this.url,
    this.title,
    this.visibility = 'public',
  });

  factory EventAsset.fromJson(Map<String, dynamic> json) => EventAsset(
    id: _int(json['id']),
    kind: _text(json['kind']) ?? 'image',
    title: _text(json['title']),
    url: _text(json['url']) ?? '',
    visibility: _text(json['visibility']) ?? 'public',
  );

  final int id;
  final String kind;
  final String? title;
  final String url;
  final String visibility;

  bool get isImage => kind == 'image';
  bool get isLink => kind == 'link';
}

/// 发给报名者的一条活动更新：取消、延期、候补转正或组织者补充说明。
class EventUpdate {
  const EventUpdate({
    required this.id,
    required this.title,
    this.body,
    this.createdAt,
  });

  factory EventUpdate.fromJson(Map<String, dynamic> json) => EventUpdate(
    id: _int(json['id']),
    title: _text(json['title']) ?? tr('活动通知'),
    body: _text(json['body']),
    createdAt: _date(json['createdAt']),
  );

  final int id;
  final String title;
  final String? body;
  final DateTime? createdAt;
}

/// 活动详情：活动本身 + 名单 + 我这台手机的报名。
class ClassEventDetail {
  const ClassEventDetail({
    required this.summary,
    this.relatedMeetings = const <RelatedMeeting>[],
    this.assets = const <EventAsset>[],
    this.updates = const <EventUpdate>[],
    this.roster = const <EventRosterEntry>[],
    this.mySignup,
    this.staffCheckin = false,
  });

  factory ClassEventDetail.fromJson(Map<String, dynamic> json) =>
      ClassEventDetail(
        summary: ClassEventSummary.fromJson(json),
        relatedMeetings: _relatedMeetings(json['relatedMeetings']),
        assets: (json['assets'] as List<dynamic>? ?? <dynamic>[])
            .whereType<Map<String, dynamic>>()
            .map(EventAsset.fromJson)
            .toList(growable: false),
        updates: (json['updates'] as List<dynamic>? ?? <dynamic>[])
            .whereType<Map<String, dynamic>>()
            .map(EventUpdate.fromJson)
            .toList(growable: false),
        roster: (json['roster'] as List<dynamic>? ?? <dynamic>[])
            .whereType<Map<String, dynamic>>()
            .map(EventRosterEntry.fromJson)
            .toList(growable: false),
        mySignup: json['mySignup'] is Map<String, dynamic>
            ? EventSignup.fromJson(json['mySignup'] as Map<String, dynamic>)
            : null,
        staffCheckin: json['staffCheckin'] == true,
      );

  final ClassEventSummary summary;
  final List<RelatedMeeting> relatedMeetings;
  final List<EventAsset> assets;
  final List<EventUpdate> updates;
  final List<EventRosterEntry> roster;
  final EventSignup? mySignup;

  /// 这台手机在这场比赛里有签到员权限（后台临时授权，到期自动失效）。
  final bool staffCheckin;

  int get id => summary.id;
  String get title => summary.title;
  String get kind => summary.kind;
  String get kindLabel => summary.kindLabel;
  String? get description => summary.description;
  DateTime? get startsAt => summary.startsAt;
  DateTime? get endsAt => summary.endsAt;
  String? get place => summary.place;
  String? get navigationAddress => summary.navigationAddress;
  String get navigationText => summary.navigationText;
  String get status => summary.status;
  String? get statusNote => summary.statusNote;
  bool get isCancelled => summary.isCancelled;
  bool get isPostponed => summary.isPostponed;
  String? get fee => summary.fee;
  String? get contact => summary.contact;
  DateTime? get signupDeadline => summary.signupDeadline;
  DateTime? get signupOpensAt => summary.signupOpensAt;
  bool get signupNotOpenYet => summary.signupNotOpenYet;
  int get capacity => summary.capacity;
  int get goingPeople => summary.goingPeople;
  int get waitlistCount => summary.waitlistCount;
  bool get allowGuests => summary.allowGuests;
  bool get askContact => summary.askContact;
  bool get rosterPublic => summary.rosterPublic;
  bool get deadlinePassed => summary.deadlinePassed;
  bool get hasEnded => summary.hasEnded;
  bool get full => summary.full;
  bool get signupOpen => summary.signupOpen;
  bool get checkinEnabled => summary.checkinEnabled;
  bool get checkinOpen => summary.checkinOpen;
  bool get staffRequired => summary.staffRequired;
  DateTime? get checkinOpensAt => summary.checkinOpensAt;
  DateTime? get checkinClosesAt => summary.checkinClosesAt;

  List<EventAsset> get images =>
      assets.where((EventAsset asset) => asset.isImage).toList(growable: false);
  List<EventAsset> get links =>
      assets.where((EventAsset asset) => asset.isLink).toList(growable: false);
}

/// 签到台查到的一条报名。一张票管一家人，按人头算人。
class StaffSignup {
  const StaffSignup({
    required this.signupId,
    required this.name,
    this.ticketCode = '',
    this.guests = const <String>[],
    this.people = 1,
    this.status = 'going',
    this.checkedInAt,
  });

  factory StaffSignup.fromJson(Map<String, dynamic> json) => StaffSignup(
    signupId: _int(json['signupId']),
    name: _text(json['name']) ?? '',
    ticketCode: _text(json['ticketCode']) ?? '',
    guests: (json['guests'] as List<dynamic>? ?? <dynamic>[])
        .whereType<String>()
        .toList(growable: false),
    people: _int(json['people']) > 0 ? _int(json['people']) : 1,
    status: _text(json['status']) ?? 'going',
    checkedInAt: _date(json['checkedInAt']),
  );

  final int signupId;
  final String name;
  final String ticketCode;
  final List<String> guests;
  final int people;
  final String status;
  final DateTime? checkedInAt;

  bool get isCheckedIn => checkedInAt != null;
  bool get isWaiting => status == 'waitlist';
  bool get canCheckin => status == 'going';

}

/// 签到结果：重复签到时后端返回原来的时间，already 说明已经被别人签过。
class StaffCheckinResult {
  const StaffCheckinResult({this.checkedInAt, this.already = false});

  final DateTime? checkedInAt;
  final bool already;
}

/// 作业里的一道题：单选或简答。
class HomeworkQuestion {
  const HomeworkQuestion({
    required this.id,
    required this.kind,
    required this.prompt,
    this.options = const <String>[],
  });

  factory HomeworkQuestion.fromJson(Map<String, dynamic> json) =>
      HomeworkQuestion(
        id: _int(json['id']),
        kind: _text(json['kind']) ?? 'single',
        prompt: _text(json['prompt']) ?? '',
        options: (json['options'] as List<dynamic>? ?? <dynamic>[])
            .whereType<String>()
            .toList(growable: false),
      );

  final int id;
  final String kind;
  final String prompt;
  final List<String> options;

  bool get isEssay => kind == 'essay';
}

/// 一道题的作答，以及组织者在这一题上的分数/评语。
class HomeworkAnswer {
  const HomeworkAnswer({
    required this.questionId,
    this.answer = '',
    this.score,
    this.comment,
  });

  factory HomeworkAnswer.fromJson(Map<String, dynamic> json) => HomeworkAnswer(
    questionId: _int(json['questionId']),
    answer: _text(json['answer']) ?? '',
    score: _text(json['score']),
    comment: _text(json['comment']),
  );

  final int questionId;
  final String answer;
  final String? score;
  final String? comment;
}

/// 这台手机在某份作业里的提交记录。
class HomeworkSubmission {
  const HomeworkSubmission({
    required this.id,
    this.name,
    this.status = 'submitted',
    this.submittedAt,
    this.gradedAt,
    this.returnedAt,
    this.answers = const <HomeworkAnswer>[],
  });

  factory HomeworkSubmission.fromJson(Map<String, dynamic> json) =>
      HomeworkSubmission(
        id: _int(json['id']),
        name: _text(json['name']),
        status: _text(json['status']) ?? 'submitted',
        submittedAt: _date(json['submittedAt']),
        gradedAt: _date(json['gradedAt']),
        returnedAt: _date(json['returnedAt']),
        answers: (json['answers'] as List<dynamic>? ?? <dynamic>[])
            .map((dynamic item) => HomeworkAnswer.fromJson(_map(item)))
            .toList(growable: false),
      );

  final int id;
  final String? name;

  /// submitted / graded / returned
  final String status;
  final DateTime? submittedAt;
  final DateTime? gradedAt;
  final DateTime? returnedAt;
  final List<HomeworkAnswer> answers;

  bool get isSubmitted => status == 'submitted';
  bool get isGraded => status == 'graded';
  bool get isReturned => status == 'returned';
}

/// 作业详情：题目、截止时间、我的提交。
class HomeworkDetail {
  const HomeworkDetail({
    required this.id,
    required this.title,
    this.description,
    this.dueAt,
    this.publishedAt,
    this.questionCount = 0,
    this.duePassed = false,
    this.canEdit = false,
    this.questions = const <HomeworkQuestion>[],
    this.mySubmission,
  });

  factory HomeworkDetail.fromJson(Map<String, dynamic> json) => HomeworkDetail(
    id: _int(json['id']),
    title: _text(json['title']) ?? tr('作业'),
    description: _text(json['description']),
    dueAt: _date(json['dueAt']),
    publishedAt: _date(json['publishedAt']),
    questionCount: _int(json['questionCount']),
    duePassed: json['duePassed'] == true,
    canEdit: json['canEdit'] == true,
    questions: (json['questions'] as List<dynamic>? ?? <dynamic>[])
        .map((dynamic item) => HomeworkQuestion.fromJson(_map(item)))
        .toList(growable: false),
    mySubmission: json['mySubmission'] == null
        ? null
        : HomeworkSubmission.fromJson(_map(json['mySubmission'])),
  );

  final int id;
  final String title;
  final String? description;
  final DateTime? dueAt;
  final DateTime? publishedAt;
  final int questionCount;
  final bool duePassed;
  final bool canEdit;
  final List<HomeworkQuestion> questions;
  final HomeworkSubmission? mySubmission;

  bool get isReturned => mySubmission?.isReturned == true;
  bool get isGraded => mySubmission?.isGraded == true;
  bool get isSubmitted => mySubmission?.isSubmitted == true;
}

/// 小组测验的摘要：课堂页列表用，带这台手机的作答状态。
class QuizSummary {
  const QuizSummary({
    required this.id,
    required this.title,
    this.description,
    this.publishedAt,
    this.questionCount = 0,
    this.myStatus = 'none',
    this.myGrade,
    this.mySubmittedAt,
  });

  factory QuizSummary.fromJson(Map<String, dynamic> json) => QuizSummary(
    id: _int(json['id']),
    title: _text(json['title']) ?? tr('测验'),
    description: _text(json['description']),
    publishedAt: _date(json['publishedAt']),
    questionCount: _int(json['questionCount']),
    myStatus: _text(json['myStatus']) ?? 'none',
    myGrade: _text(json['myGrade']),
    mySubmittedAt: _date(json['mySubmittedAt']),
  );

  final int id;
  final String title;
  final String? description;
  final DateTime? publishedAt;
  final int questionCount;

  /// none / draft / submitted / graded / locked
  final String myStatus;
  final String? myGrade;
  final DateTime? mySubmittedAt;

  bool get isGraded => myStatus == 'graded';
  bool get isSubmitted => myStatus == 'submitted';
  bool get isLocked => myStatus == 'locked';
  bool get isDraft => myStatus == 'draft';
  bool get isDone => myStatus == 'submitted' || myStatus == 'graded';

  /// 课堂页每条测验右边的状态文案。
  String get statusLabel {
    if (isGraded) {
      final String? grade = myGrade;
      return grade == null ? tr('已批改') : tr('成绩 $grade', 'Grade $grade');
    }
    if (isSubmitted) return tr('已提交，待批改');
    if (isLocked) return tr('作答已锁定');
    if (isDraft) return tr('继续作答');
    return tr('共 $questionCount 题', '$questionCount questions');
  }
}

/// 一道题：单选或简答。
class QuizQuestion {
  const QuizQuestion({
    required this.id,
    required this.kind,
    required this.prompt,
    this.options = const <String>[],
  });

  factory QuizQuestion.fromJson(Map<String, dynamic> json) => QuizQuestion(
    id: _int(json['id']),
    kind: _text(json['kind']) ?? 'single',
    prompt: _text(json['prompt']) ?? '',
    options: (json['options'] as List<dynamic>? ?? <dynamic>[])
        .whereType<String>()
        .toList(growable: false),
  );

  final int id;
  final String kind;
  final String prompt;
  final List<String> options;

  bool get isEssay => kind == 'essay';
}

class QuizAnswerInfo {
  const QuizAnswerInfo({required this.questionId, required this.answer});

  factory QuizAnswerInfo.fromJson(Map<String, dynamic> json) => QuizAnswerInfo(
    questionId: _int(json['questionId']),
    answer: _text(json['answer']) ?? '',
  );

  final int questionId;
  final String answer;
}

/// 批改后开放查看时，一道题的题干、我的作答和参考答案。
class QuizReviewItem {
  const QuizReviewItem({
    required this.questionId,
    required this.prompt,
    this.kind = 'single',
    this.options = const <String>[],
    this.answer = '',
    this.answerKey = '',
  });

  factory QuizReviewItem.fromJson(Map<String, dynamic> json) => QuizReviewItem(
    questionId: _int(json['questionId']),
    prompt: _text(json['prompt']) ?? '',
    kind: _text(json['kind']) ?? 'single',
    options: (json['options'] as List<dynamic>? ?? <dynamic>[])
        .whereType<String>()
        .toList(growable: false),
    answer: _text(json['answer']) ?? '',
    answerKey: _text(json['answerKey']) ?? '',
  );

  final int questionId;
  final String prompt;
  final String kind;
  final List<String> options;
  final String answer;
  final String answerKey;

  bool get isEssay => kind == 'essay';
}

/// 这台手机在某次测验里的作答记录。
class QuizSubmission {
  const QuizSubmission({
    required this.id,
    this.name,
    this.status = 'submitted',
    this.grade,
    this.comment,
    this.submittedAt,
    this.lockedAt,
    this.lockedReason,
    this.answers = const <QuizAnswerInfo>[],
  });

  factory QuizSubmission.fromJson(Map<String, dynamic> json) => QuizSubmission(
    id: _int(json['id']),
    name: _text(json['name']),
    status: _text(json['status']) ?? 'submitted',
    grade: _text(json['grade']),
    comment: _text(json['comment']),
    submittedAt: _date(json['submittedAt']),
    lockedAt: _date(json['lockedAt']),
    lockedReason: _text(json['lockedReason']),
    answers: (json['answers'] as List<dynamic>? ?? <dynamic>[])
        .map((dynamic item) => QuizAnswerInfo.fromJson(_map(item)))
        .toList(growable: false),
  );

  final int id;
  final String? name;

  /// draft / submitted / graded / locked
  final String status;
  final String? grade;
  final String? comment;
  final DateTime? submittedAt;
  final DateTime? lockedAt;
  final String? lockedReason;

  /// 只有还没交（草稿 / 锁定）时才由后端下发，交卷后拿不到
  final List<QuizAnswerInfo> answers;

  bool get isGraded => status == 'graded';
  bool get isSubmitted => status == 'submitted';
  bool get isLocked => status == 'locked';
  bool get isDraft => status == 'draft';
  bool get isDone => status == 'submitted' || status == 'graded';
}

/// 测验详情：交卷后后端不再下发题目，避免看到自己写了什么。
class QuizDetail {
  const QuizDetail({
    required this.id,
    required this.title,
    this.description,
    this.publishedAt,
    this.questionCount = 0,
    this.questions = const <QuizQuestion>[],
    this.review = const <QuizReviewItem>[],
    this.mySubmission,
  });

  factory QuizDetail.fromJson(Map<String, dynamic> json) => QuizDetail(
    id: _int(json['id']),
    title: _text(json['title']) ?? tr('测验'),
    description: _text(json['description']),
    publishedAt: _date(json['publishedAt']),
    questionCount: _int(json['questionCount']),
    questions: (json['questions'] as List<dynamic>? ?? <dynamic>[])
        .map((dynamic item) => QuizQuestion.fromJson(_map(item)))
        .toList(growable: false),
    review: (json['review'] as List<dynamic>? ?? <dynamic>[])
        .map((dynamic item) => QuizReviewItem.fromJson(_map(item)))
        .toList(growable: false),
    mySubmission: json['mySubmission'] == null
        ? null
        : QuizSubmission.fromJson(_map(json['mySubmission'])),
  );

  final int id;
  final String title;
  final String? description;
  final DateTime? publishedAt;
  final int questionCount;
  final List<QuizQuestion> questions;

  /// 只有已批改且后台勾选了「允许查看」时才有内容
  final List<QuizReviewItem> review;
  final QuizSubmission? mySubmission;
}

/// 全站搜索结果：公告、系列、单集分组。
class SearchResults {
  const SearchResults({
    this.query = '',
    this.announcements = const <AnnouncementBrief>[],
    this.series = const <SeriesInfo>[],
    this.episodes = const <EpisodeInfo>[],
  });

  factory SearchResults.fromJson(Map<String, dynamic> json) => SearchResults(
    query: _text(json['query']) ?? '',
    announcements: (json['announcements'] as List<dynamic>? ?? <dynamic>[])
        .map((dynamic item) => AnnouncementBrief.fromJson(_map(item)))
        .toList(growable: false),
    series: (json['series'] as List<dynamic>? ?? <dynamic>[])
        .map((dynamic item) => SeriesInfo.fromJson(_map(item)))
        .toList(growable: false),
    episodes: (json['episodes'] as List<dynamic>? ?? <dynamic>[])
        .map((dynamic item) => EpisodeInfo.fromJson(_map(item)))
        .toList(growable: false),
  );

  final String query;
  final List<AnnouncementBrief> announcements;
  final List<SeriesInfo> series;
  final List<EpisodeInfo> episodes;

  int get total => announcements.length + series.length + episodes.length;

  bool get isEmpty => total == 0;
}

// ---------------------------------------------------------------- 现场游戏

/// App 向 QJW 后端换到的短时游戏票。
class GameTicket {
  const GameTicket({
    required this.token,
    required this.gameOrigin,
    required this.expiresAt,
  });

  factory GameTicket.fromJson(Map<String, dynamic> json) {
    final String? token = _text(json['token']);
    final String? origin = _text(json['gameOrigin']);
    if (token == null || origin == null) {
      throw FormatException(tr('游戏票不完整', 'The game ticket is incomplete'));
    }
    final int expiry = _int(json['expiresAt']);
    return GameTicket(
      token: token,
      gameOrigin: origin.replaceAll(RegExp(r'/+$'), ''),
      expiresAt: expiry > 0
          ? DateTime.fromMillisecondsSinceEpoch(expiry)
          : DateTime.now().add(const Duration(hours: 2)),
    );
  }

  final String token;
  final String gameOrigin;
  final DateTime expiresAt;

  bool get isExpired => !expiresAt.isAfter(DateTime.now());
}

/// 课堂页轮询到的进行中游戏。没有游戏时 active 为 false。
class GameActiveInfo {
  const GameActiveInfo({
    this.active = false,
    this.title = '',
    this.state = '',
    this.playerCount = 0,
    this.questionCount = 0,
    this.locked = false,
    this.alreadyJoined = false,
    this.joinable = false,
    this.maxPlayers = 25,
  });

  factory GameActiveInfo.fromJson(Map<String, dynamic> json) => GameActiveInfo(
    active: json['active'] == true,
    title: _text(json['title']) ?? '',
    state: _text(json['state']) ?? '',
    playerCount: _int(json['playerCount']),
    questionCount: _int(json['questionCount']),
    locked: json['locked'] == true,
    alreadyJoined: json['alreadyJoined'] == true,
    joinable: json['joinable'] == true,
    maxPlayers: _int(json['maxPlayers']) > 0 ? _int(json['maxPlayers']) : 25,
  );

  final bool active;
  final String title;
  final String state;
  final int playerCount;
  final int questionCount;
  final bool locked;

  /// 这台设备已经在这场房间里：开题后仍然允许回到自己的座位。
  final bool alreadyJoined;
  final bool joinable;
  final int maxPlayers;
}

/// 课堂页轮询到的「城市捉迷藏」房间。主持人没开房时 active 为 false。
class HideActiveInfo {
  const HideActiveInfo({
    this.active = false,
    this.code = '',
    this.title = '',
    this.mode = 'out',
    this.playerCount = 0,
    this.endsAt = 0,
    this.joinable = false,
    this.alreadyJoined = false,
  });

  factory HideActiveInfo.fromJson(Map<String, dynamic> json) => HideActiveInfo(
    active: json['active'] == true,
    code: _text(json['code']) ?? '',
    title: _text(json['title']) ?? '',
    mode: _text(json['mode']) ?? 'out',
    playerCount: _int(json['playerCount']),
    endsAt: _int(json['endsAt']),
    joinable: json['joinable'] == true,
    alreadyJoined: json['alreadyJoined'] == true,
  );

  final bool active;
  final String code;
  final String title;

  /// out = 被抓后出局观战，convert = 被抓后变成抓捕者。
  final String mode;
  final int playerCount;
  final int endsAt;
  final bool joinable;
  final bool alreadyJoined;

  bool get convert => mode == 'convert';
}

/// WebSocket joined 里下发的房间信息。
class GameRoomInfo {
  const GameRoomInfo({
    this.title = '',
    this.state = 'lobby',
    this.playerCount = 0,
    this.questionCount = 0,
    this.locked = false,
  });

  factory GameRoomInfo.fromJson(Map<String, dynamic> json) => GameRoomInfo(
    title: _text(json['title']) ?? '',
    state: _text(json['state']) ?? 'lobby',
    playerCount: _int(json['playerCount']),
    questionCount: _int(json['questionCount']),
    locked: json['locked'] == true,
  );

  final String title;
  final String state;
  final int playerCount;
  final int questionCount;
  final bool locked;
}

/// 玩家在大厅收到的一帧。preScene 只用于兼容 joined 后立即下发。
class GameLobbyInfo {
  const GameLobbyInfo({
    this.title = '',
    this.playerCount = 0,
    this.questionCount = 0,
    this.locked = false,
  });

  factory GameLobbyInfo.fromJson(Map<String, dynamic> json) => GameLobbyInfo(
    title: _text(json['title']) ?? '',
    playerCount: _int(json['playerCount']),
    questionCount: _int(json['questionCount']),
    locked: json['locked'] == true,
  );

  final String title;
  final int playerCount;
  final int questionCount;
  final bool locked;
}

/// 一道题。remainingMs 是服务器按发送那一刻算出的剩余时间，
/// 手机只从这里开始本地倒数，不依赖手机时钟是否准确。
class GameQuestion {
  const GameQuestion({
    required this.index,
    required this.total,
    required this.prompt,
    required this.options,
    required this.timeLimit,
    required this.remainingMs,
    this.kind = 'single',
    this.answeredChoice,
    this.answeredChoices = const <int>[],
  });

  factory GameQuestion.fromJson(Map<String, dynamic> json) => GameQuestion(
    index: _int(json['index']),
    total: _int(json['total']),
    prompt: _text(json['prompt']) ?? '',
    options: (json['options'] as List<dynamic>? ?? <dynamic>[])
        .whereType<String>()
        .map((String value) => value.trim())
        .where((String value) => value.isNotEmpty)
        .take(4)
        .toList(growable: false),
    timeLimit: _int(json['timeLimit']) > 0 ? _int(json['timeLimit']) : 20,
    remainingMs: _int(json['remainingMs']).clamp(0, 60 * 60 * 1000),
    kind: _text(json['kind']) ?? 'single',
    answeredChoice: json['answeredChoice'] is num
        ? (json['answeredChoice'] as num).toInt()
        : null,
    answeredChoices:
        (json['answeredChoices'] as List<dynamic>? ?? const <dynamic>[])
            .whereType<num>()
            .map((num value) => value.toInt())
            .toList(growable: false),
  );

  final int index;
  final int total;
  final String prompt;
  final List<String> options;
  final int timeLimit;
  final int remainingMs;
  final String kind;
  final int? answeredChoice;
  final List<int> answeredChoices;

  bool get isMulti => kind == 'multi';
  bool get isPoll => kind == 'poll';

  /// 从收到消息起过了 [elapsed] 后的剩余毫秒数，永远不小于 0。
  int remainingMsAt(Duration elapsed) {
    final int left = remainingMs - elapsed.inMilliseconds;
    return left < 0 ? 0 : left;
  }

  int remainingSecondsAt(Duration elapsed) =>
      (remainingMsAt(elapsed) + 999) ~/ 1000;

  double progressAt(Duration elapsed) {
    final int timer = timeLimit * 1000;
    if (timer <= 0) return 0;
    return (remainingMsAt(elapsed) / timer).clamp(0, 1);
  }
}

/// 收到 answer_ack 后的轻量状态。
class GameAnswerAck {
  const GameAnswerAck({
    required this.choice,
    this.choices = const <int>[],
    this.answerCount = 0,
    this.playerCount = 0,
  });

  factory GameAnswerAck.fromJson(Map<String, dynamic> json) => GameAnswerAck(
    choice: _int(json['choice']),
    choices: (json['choices'] as List<dynamic>? ?? const <dynamic>[])
        .whereType<num>()
        .map((num value) => value.toInt())
        .toList(growable: false),
    answerCount: _int(json['answerCount']),
    playerCount: _int(json['playerCount']),
  );

  final int choice;
  final List<int> choices;
  final int answerCount;
  final int playerCount;
}

/// 公布答案时只给玩家自己的结果。
class GameReveal {
  const GameReveal({
    required this.index,
    required this.total,
    required this.correctIndex,
    this.kind = 'single',
    this.correctIndices = const <int>[],
    this.choices = const <int>[],
    this.choice,
    this.correct = false,
    this.points = 0,
    this.score = 0,
    this.rank = 0,
    this.answerCount = 0,
    this.playerCount = 0,
  });

  factory GameReveal.fromJson(Map<String, dynamic> json) => GameReveal(
    index: _int(json['index']),
    total: _int(json['total']),
    correctIndex: _int(json['correctIndex']),
    kind: _text(json['kind']) ?? 'single',
    correctIndices: (json['correctIndices'] as List<dynamic>? ?? const <dynamic>[])
        .whereType<num>()
        .map((num value) => value.toInt())
        .toList(growable: false),
    choices: (json['choices'] as List<dynamic>? ?? const <dynamic>[])
        .whereType<num>()
        .map((num value) => value.toInt())
        .toList(growable: false),
    choice: json['choice'] is num ? (json['choice'] as num).toInt() : null,
    correct: json['correct'] == true,
    points: _int(json['points']),
    score: _int(json['score']),
    rank: _int(json['rank']),
    answerCount: _int(json['answerCount']),
    playerCount: _int(json['playerCount']),
  );

  final int index;
  final int total;
  final int correctIndex;
  final String kind;
  final List<int> correctIndices;
  final List<int> choices;
  final int? choice;
  final bool correct;

  bool get isMulti => kind == 'multi';
  bool get isPoll => kind == 'poll';
  final int points;
  final int score;
  final int rank;
  final int answerCount;
  final int playerCount;

  bool get unanswered => choice == null;
}

class GamePodiumEntry {
  const GamePodiumEntry({
    required this.name,
    required this.score,
    required this.rank,
  });

  factory GamePodiumEntry.fromJson(Map<String, dynamic> json) =>
      GamePodiumEntry(
        name: _text(json['name']) ?? tr('玩家', 'Player'),
        score: _int(json['score']),
        rank: _int(json['rank']),
      );

  final String name;
  final int score;
  final int rank;
}

/// 最终页只带自己的成绩和前三名；完整报告在主持网页。
class GameFinalResult {
  const GameFinalResult({
    this.score = 0,
    this.rank = 0,
    this.totalPlayers = 0,
    this.correctCount = 0,
    this.answeredCount = 0,
    this.totalQuestions = 0,
    this.podium = const <GamePodiumEntry>[],
  });

  factory GameFinalResult.fromJson(Map<String, dynamic> json) =>
      GameFinalResult(
        score: _int(json['score']),
        rank: _int(json['rank']),
        totalPlayers: _int(json['totalPlayers']),
        correctCount: _int(json['correctCount']),
        answeredCount: _int(json['answeredCount']),
        totalQuestions: _int(json['totalQuestions']),
        podium: (json['podium'] as List<dynamic>? ?? <dynamic>[])
            .whereType<Map<String, dynamic>>()
            .map(GamePodiumEntry.fromJson)
            .take(3)
            .toList(growable: false),
      );

  final int score;
  final int rank;
  final int totalPlayers;
  final int correctCount;
  final int answeredCount;
  final int totalQuestions;
  final List<GamePodiumEntry> podium;
}
