import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'api_cache.dart';
import 'app_language.dart';
import 'bible_reference.dart';
import 'api_error.dart';
import 'models.dart';
import 'net_status.dart';
import 'notifications.dart';
import 'session.dart';

export 'api_error.dart';

/// 小青开关：后端只在「开启 + 已配置 Key + 测试通过」时返回 true。
class AiConfig {
  const AiConfig({required this.enabled, required this.dailyLimit});

  factory AiConfig.fromJson(Map<String, dynamic> json) => AiConfig(
    enabled: json['enabled'] == true,
    dailyLimit: json['dailyLimit'] is num
        ? (json['dailyLimit'] as num).toInt()
        : 10,
  );

  final bool enabled;
  final int dailyLimit;
}

/// 只读接口的客户端。所有方法失败都抛 [ApiException]。
class Api {
  const Api._();

  static const Duration _timeout = Duration(seconds: 15);

  /// 取一份数据：先走网络，成功就写进缓存；断网时拿上一次缓存顶上。
  /// 不再因为一次断网就整页报错。
  static Future<dynamic> _get(String path, {bool cache = true}) async {
    try {
      final dynamic body = await _fetch(path);
      NetStatus.instance.noteSuccess();
      if (cache) unawaited(ApiCache.write(path, body));
      return body;
    } on ApiException catch (error) {
      if (error.network) {
        NetStatus.instance.noteFailure();
        if (cache) {
          final Object? cached = await ApiCache.read(path);
          if (cached != null) return cached;
          // 断网且这页从没缓存过：说清楚原因，别让用户以为服务坏了
          throw ApiException(tr('离线了，这一页还没缓存过。联网打开一次，之后就能离线看'), network: true);
        }
      }
      rethrow;
    }
  }

  static Future<dynamic> _fetch(String path) async {
    final Uri uri = Uri.parse('${AppSession.baseUrl}$path');
    final http.Response response;
    try {
      response = await http
          .get(
            uri,
            headers: <String, String>{
              'accept': 'application/json',
              ...AppSession.headers,
            },
          )
          .timeout(_timeout);
    } on TimeoutException {
      throw ApiException(tr('网络有点慢，稍等一下再试'), network: true);
    } catch (_) {
      throw ApiException(tr('网络好像不太稳定，请稍后再试'), network: true);
    }

    return _decode(response);
  }

  static dynamic _decode(http.Response response) {
    final String text = utf8.decode(response.bodyBytes, allowMalformed: true);
    dynamic body;
    if (text.isNotEmpty) {
      try {
        body = jsonDecode(text);
      } catch (_) {
        body = null;
      }
    }

    if (response.statusCode >= 500) {
      throw ApiException(tr('内容暂时打不开，请稍后再试'), status: response.statusCode);
    }
    if (response.statusCode >= 400) {
      final String message = body is Map && body['error'] is String
          ? body['error'] as String
          : tr('内容暂时打不开，请稍后再试');
      throw ApiException(message, status: response.statusCode);
    }
    if (body == null) {
      throw ApiException(tr('内容暂时打不开，请稍后再试'));
    }
    return body;
  }

  /// 举报一条小青回答：只发这一轮问答，服务端不保存整段聊天。
  static Future<void> reportAi({
    required String question,
    required String reply,
    required String reason,
  }) async {
    await _post('/api/ai/report', <String, dynamic>{
      'message': question,
      'reply': reply,
      'reason': reason,
    });
  }

  /// 删除这台手机在服务器上的全部数据；成功后通行证立即失效。
  static Future<void> deleteDeviceData() async {
    await _post('/api/device/delete', const <String, dynamic>{});
  }

  /// 写操作：提交测验、存草稿、锁定都走这里。
  static Future<dynamic> _post(String path, Map<String, dynamic> body) async {
    final Uri uri = Uri.parse('${AppSession.baseUrl}$path');
    final http.Response response;
    try {
      response = await http
          .post(
            uri,
            headers: <String, String>{
              'accept': 'application/json',
              'content-type': 'application/json',
              ...AppSession.headers,
            },
            body: jsonEncode(body),
          )
          .timeout(_timeout);
    } on TimeoutException {
      throw ApiException(tr('网络有点慢，稍等一下再试'), network: true);
    } catch (_) {
      throw ApiException(tr('网络好像不太稳定，请稍后再试'), network: true);
    }
    return _decode(response);
  }

  static List<Map<String, dynamic>> _answersPayload(Map<int, String> answers) =>
      answers.entries
          .map(
            (MapEntry<int, String> entry) => <String, dynamic>{
              'questionId': entry.key,
              'answer': entry.value,
            },
          )
          .toList(growable: false);

  static Map<String, dynamic> _asMap(dynamic body) {
    if (body is Map<String, dynamic>) return body;
    throw ApiException(tr('内容暂时打不开，请稍后再试'));
  }

  /// 上一次首页数据是不是用的离线缓存。
  /// 开屏提醒只在实时数据上弹，缓存里的旧提醒不弹。
  static bool lastHomeWasCached = false;

  /// 小青有没有开启。关闭或读取失败都按不显示处理。
  static Future<AiConfig> aiConfig() async {
    final dynamic body = await _get('/api/ai/config', cache: false);
    return AiConfig.fromJson(_asMap(body));
  }

  /// 小青流式回答：后端转发 OpenAI 兼容的 SSE，这里只取 delta.content。
  static Stream<String> aiChatStream({
    required String message,
    required String surface,
    BibleReference? bibleRef,
    bool aiConsent = false,
    List<Map<String, String>> history = const <Map<String, String>>[],
  }) async* {
    final http.Request request = http.Request(
      'POST',
      Uri.parse('${AppSession.baseUrl}/api/ai/chat'),
    );
    request.headers.addAll(<String, String>{
      'accept': 'text/event-stream',
      'content-type': 'application/json',
      ...AppSession.headers,
    });
    request.body = jsonEncode(<String, dynamic>{
      'message': message,
      'surface': surface,
      'lang': AppLanguageController.instance.isEnglish ? 'en' : 'zh',
      // 新版 App 会走同意流程；旧版不带这个字段，后端继续按原行为回答。
      'aiConsentSupported': true,
      'aiConsent': aiConsent,
      // 只带最近几轮，让追问能接上；服务端还会再截一次。
      if (history.isNotEmpty) 'history': history,
      if (bibleRef != null) ...<String, dynamic>{
        'bookId': bibleRef.book.id,
        'chapter': bibleRef.chapter,
        if (bibleRef.verse != null) 'verse': bibleRef.verse,
      },
    });

    final http.Client client = http.Client();
    try {
      final http.StreamedResponse response = await client
          .send(request)
          .timeout(const Duration(seconds: 60));
      if (response.statusCode >= 400) {
        final String text = await response.stream.bytesToString();
        String error = tr('小青暂时连不上，请稍后再试');
        String? code;
        try {
          final dynamic body = jsonDecode(text);
          if (body is Map) {
            if (body['error'] is String) error = body['error'] as String;
            if (body['code'] is String) code = body['code'] as String;
          }
        } catch (_) {
          // 保留默认提示
        }
        throw ApiException(error, status: response.statusCode, code: code);
      }

      final Stream<String> lines = response.stream
          .transform(utf8.decoder)
          .transform(const LineSplitter());
      await for (final String line in lines) {
        if (!line.startsWith('data:')) continue;
        final String data = line.substring(5).trim();
        if (data.isEmpty) continue;
        if (data == '[DONE]') break;
        dynamic body;
        try {
          body = jsonDecode(data);
        } catch (_) {
          continue;
        }
        if (body is! Map) continue;
        if (body['error'] is String) {
          throw ApiException(body['error'] as String);
        }
        final dynamic choices = body['choices'];
        if (choices is! List || choices.isEmpty) continue;
        final dynamic choice = choices.first;
        if (choice is! Map) continue;
        final dynamic delta = choice['delta'];
        if (delta is! Map) continue;
        final dynamic content = delta['content'];
        if (content is String && content.isNotEmpty) yield content;
      }
    } on TimeoutException {
      throw ApiException(tr('小青想得有点久，请再试一次'), network: true);
    } finally {
      client.close();
    }
  }

  /// 首页：轮播 + 参加聚会 + 本周公告 + 开屏提醒
  static Future<HomeData> home() async {
    final dynamic body = await _get('/api/home');
    lastHomeWasCached = NetStatus.instance.offline;
    return HomeData.fromJson(_asMap(body));
  }

  /// 生成活动分享页链接（带随机 token，按 id 猜不到）；活动没发布时后端拒绝。
  static Future<String> eventShareUrl(int id) async {
    final dynamic body = await _post('/api/events/$id/share', <String, dynamic>{});
    final String url = body is Map && body['url'] is String
        ? (body['url'] as String).trim()
        : '';
    if (url.isEmpty) {
      throw ApiException(tr('分享链接生成失败，请稍后再试'));
    }
    return url;
  }

  /// 给首页视频生成一个只读外链；后台关闭分享时后端会拒绝。
  static Future<String> shareVideo({required int cardId}) async {
    final Map<String, dynamic> body = _asMap(
      await _post('/api/videos/share', <String, dynamic>{'cardId': cardId}),
    );
    final String? url = body['url'] is String ? body['url'] as String : null;
    if (url == null || url.trim().isEmpty) {
      throw ApiException(tr('分享链接生成失败，请稍后再试'));
    }
    return url;
  }

  /// App 通知：最近发布的公告、课堂通知、测验、作业和单集。
  /// 不走缓存，轮询时每次都问后端要最新的。
  static Future<List<AppUpdateItem>> updates() async {
    final Map<String, dynamic> body = _asMap(
      await _get('/api/updates', cache: false),
    );
    final dynamic items = body['items'];
    if (items is! List) return const <AppUpdateItem>[];
    final List<AppUpdateItem> result = <AppUpdateItem>[];
    for (final dynamic item in items) {
      if (item is! Map) continue;
      try {
        final AppUpdateItem update = AppUpdateItem.fromJson(
          item.map(
            (dynamic key, dynamic value) =>
                MapEntry<String, dynamic>('$key', value),
          ),
        );
        if (update.id > 0) result.add(update);
      } catch (_) {
        // 单条格式不对就跳过，别让整次轮询失败
      }
    }
    return result;
  }

  /// 普通 / 特别 / 生命河 系列列表。传 category 就只要这一类，顺序由后端排好。
  /// 传 limit / offset 就只取一页，列表多的时候往下滑再要下一页。
  static Future<List<SeriesInfo>> series({
    String? category,
    int? limit,
    int? offset,
  }) async {
    final List<String> params = <String>[
      if (category != null && category.isNotEmpty)
        'category=${Uri.encodeQueryComponent(category)}',
      if (limit != null && limit > 0) 'limit=$limit',
      if (offset != null && offset > 0) 'offset=$offset',
    ];
    final String path =
        '/api/series${params.isEmpty ? '' : '?${params.join('&')}'}';
    final dynamic body = await _get(path);
    if (body is! List) throw ApiException(tr('内容暂时打不开，请稍后再试'));
    return body
        .whereType<Map<String, dynamic>>()
        .map(SeriesInfo.fromJson)
        .toList(growable: false);
  }

  /// 系列详情（含单集列表）。单集也按页取，往下滑再要下一页。
  static Future<SeriesDetail> seriesDetail(
    int id, {
    int? limit,
    int? offset,
  }) async {
    final List<String> params = <String>[
      if (limit != null && limit > 0) 'limit=$limit',
      if (offset != null && offset > 0) 'offset=$offset',
    ];
    final String path =
        '/api/series/$id${params.isEmpty ? '' : '?${params.join('&')}'}';
    return SeriesDetail.fromJson(_asMap(await _get(path)));
  }

  /// 单集详情
  static Future<EpisodeInfo> episode(int id) async =>
      EpisodeInfo.fromJson(_asMap(await _get('/api/episodes/$id')));

  /// 公告详情
  static Future<AnnouncementDetail> announcement(int id) async =>
      AnnouncementDetail.fromJson(_asMap(await _get('/api/announcements/$id')));

  /// 小组：小组信息 + 聚会 + 祷告事项 + 年度主题 / 讲员 / 简介
  static Future<GroupData> group() async =>
      GroupData.fromJson(_asMap(await _get('/api/group')));

  /// 讲员详情：简介、课程、背景，以及 TA 讲过的单集。
  /// 单集按页取，传 limit / offset；不传就是全部。
  static Future<SpeakerInfo> speaker(int id, {int? limit, int? offset}) async {
    final List<String> params = <String>[
      if (limit != null && limit > 0) 'limit=$limit',
      if (offset != null && offset > 0) 'offset=$offset',
    ];
    final String path =
        '/api/group/speakers/$id${params.isEmpty ? '' : '?${params.join('&')}'}';
    return SpeakerInfo.fromJson(_asMap(await _get(path)));
  }

  /// 全站搜索：公告、系列、单集。空关键词直接返回空结果，不发请求。
  static Future<SearchResults> search(String query) async {
    final String keyword = query.trim();
    if (keyword.isEmpty) return const SearchResults();
    return SearchResults.fromJson(
      _asMap(
        await _get(
          '/api/search?q=${Uri.encodeQueryComponent(keyword)}',
          cache: false,
        ),
      ),
    );
  }

  /// 全部聚会，顺序由后端按后台的顺序排好。
  static Future<List<MeetingInfo>> meetings() async {
    final dynamic body = await _get('/api/meetings');
    if (body is! List) throw ApiException(tr('内容暂时打不开，请稍后再试'));
    return body
        .whereType<Map<String, dynamic>>()
        .map(MeetingInfo.fromJson)
        .toList(growable: false);
  }

  /// 指定一场聚会；找不到时返回 null。
  static Future<MeetingInfo?> meeting(int id) async {
    try {
      return MeetingInfo.fromJson(_asMap(await _get('/api/meetings/$id')));
    } on ApiException catch (error) {
      if (error.status == 404) return null;
      rethrow;
    }
  }

  /// 课堂页的测验列表：联网时拿最新状态，断网时用上一次成功的结果。
  static Future<List<QuizSummary>> quizzes() async {
    final dynamic body = await _get('/api/quizzes');
    if (body is! List) throw ApiException(tr('内容暂时打不开，请稍后再试'));
    return body
        .whereType<Map<String, dynamic>>()
        .map(QuizSummary.fromJson)
        .toList(growable: false);
  }

  /// 课堂通知：只拿已发布的，最新的在最前面；断网时用缓存。
  static Future<List<ClassNotice>> notices() async {
    final dynamic body = await _get('/api/notices');
    if (body is! List) throw ApiException(tr('内容暂时打不开，请稍后再试'));
    return body
        .whereType<Map<String, dynamic>>()
        .map(ClassNotice.fromJson)
        .toList(growable: false);
  }

  /// 课堂流：测验、作业、通知、活动按发布时间混排，一次一页。
  /// [cursor] 用上一页返回的 nextCursor；第一页不传，断网时用缓存。
  static Future<ClassFeedPage> classFeed({
    String? cursor,
    int limit = 20,
  }) async {
    final bool first = cursor == null || cursor.isEmpty;
    final String path =
        '/api/class/feed?limit=$limit'
        '${first ? '' : '&cursor=${Uri.encodeQueryComponent(cursor)}'}';
    return ClassFeedPage.fromJson(_asMap(await _get(path, cache: first)));
  }

  /// 单条课堂通知的全文。通知中心里只有摘要，点开时再取。
  static Future<ClassNotice> notice(int id) async =>
      ClassNotice.fromJson(_asMap(await _get('/api/notices/$id')));

  /// 课堂作业：已发布的问卷，断网时用上一次缓存。
  static Future<List<HomeworkSummary>> homeworks() async {
    final dynamic body = await _get('/api/homeworks');
    if (body is! List) throw ApiException(tr('内容暂时打不开，请稍后再试'));
    return body
        .whereType<Map<String, dynamic>>()
        .map(HomeworkSummary.fromJson)
        .toList(growable: false);
  }

  /// 单份作业。
  static Future<HomeworkDetail> homework(int id) async =>
      HomeworkDetail.fromJson(_asMap(await _get('/api/homeworks/$id')));

  /// 交作业：一台手机一份，提交后要等组织者批改或发回修正。
  static Future<void> submitHomework(
    int id, {
    required String name,
    required Map<int, String> answers,
  }) async {
    await _post('/api/homeworks/$id/submit', <String, dynamic>{
      'name': name,
      'answers': _answersPayload(answers),
    });
  }

  /// 课堂活动：已发布的，最新发布的在前，带这台手机的报名状态。
  static Future<List<ClassEventSummary>> events() async {
    final dynamic body = await _get('/api/events');
    if (body is! List) throw ApiException(tr('内容暂时打不开，请稍后再试'));
    return body
        .whereType<Map<String, dynamic>>()
        .map(ClassEventSummary.fromJson)
        .toList(growable: false);
  }

  /// 单场活动：名单和这台手机的报名。
  static Future<ClassEventDetail> event(int id) async =>
      ClassEventDetail.fromJson(_asMap(await _get('/api/events/$id')));

  /// 报名 / 改报名：一台手机一场只有一条，重复调用就是修改。
  /// 返回 going 或 waitlist（名额满了会自动进候补）。
  static Future<String> signupEvent(
    int id, {
    required String name,
    List<String> guests = const <String>[],
    String contact = '',
    String note = '',
  }) async {
    final dynamic body = await _post(
      '/api/events/$id/signup',
      <String, dynamic>{
        'name': name,
        'guests': guests,
        'contact': contact,
        'note': note,
      },
    );
    if (body is Map && body['status'] is String) {
      return body['status'] as String;
    }
    return 'going';
  }

  /// 取消报名：名额立刻放出来，候补的人可能自动转正。
  static Future<void> cancelEvent(int id) async {
    await _post('/api/events/$id/cancel', const <String, dynamic>{});
  }

  /// 已报名设备签到；同行人跟着这一条报名一起算到场。
  /// 返回签到时间，重复调用会拿到原签到时间。
  static Future<DateTime?> checkinEvent(int id) async {
    final dynamic body = await _post(
      '/api/events/$id/checkin',
      const <String, dynamic>{},
    );
    final Object? raw = body is Map ? body['checkedInAt'] : null;
    return raw is String ? DateTime.tryParse(raw) : null;
  }

  /// 签到台：按票号、姓名、电话或同行人找报名；不带关键词就是整份名单。
  static Future<List<StaffSignup>> staffLookup(
    int eventId, {
    String query = '',
  }) async {
    final String keyword = query.trim();
    final String path =
        '/api/staff/events/$eventId/signups'
        '${keyword.isEmpty ? '' : '?q=${Uri.encodeQueryComponent(keyword)}'}';
    final dynamic body = await _get(path, cache: false);
    final dynamic items = body is Map ? body['items'] : null;
    if (items is! List) return const <StaffSignup>[];
    return items
        .whereType<Map<String, dynamic>>()
        .map(StaffSignup.fromJson)
        .toList(growable: false);
  }

  /// 工作人员代签到；重复调用返回原来的签到时间，already 说明已被别人签过。
  static Future<StaffCheckinResult> staffCheckin(
    int eventId,
    int signupId,
  ) async {
    final dynamic body = await _post(
      '/api/staff/events/$eventId/checkin',
      <String, dynamic>{'signupId': signupId},
    );
    final Object? raw = body is Map ? body['checkedInAt'] : null;
    return StaffCheckinResult(
      checkedInAt: raw is String ? DateTime.tryParse(raw) : null,
      already: body is Map && body['already'] == true,
    );
  }

  /// 撤销签到，回到「还没到」。
  static Future<void> staffUndo(int eventId, int signupId) async {
    await _post(
      '/api/staff/events/$eventId/checkin/undo',
      <String, dynamic>{'signupId': signupId},
    );
  }

  /// 现场加人：给没报名、没手机的人补一条，返回 going 或 waitlist。
  static Future<String> staffAddSignup(
    int eventId, {
    required String name,
    List<String> guests = const <String>[],
  }) async {
    final dynamic body = await _post(
      '/api/staff/events/$eventId/signups',
      <String, dynamic>{'name': name, 'guests': guests},
    );
    return body is Map && body['status'] is String
        ? body['status'] as String
        : 'going';
  }

  /// 单个测验。交过之后后端不会下发题目和答案。
  static Future<QuizDetail> quiz(int id) async =>
      QuizDetail.fromJson(_asMap(await _get('/api/quizzes/$id', cache: false)));

  /// 答题时存一份草稿（切下一题、离开页面时）。
  static Future<void> saveQuizProgress(
    int id, {
    required String name,
    required Map<int, String> answers,
  }) async {
    await _post('/api/quizzes/$id/progress', <String, dynamic>{
      'name': name,
      'answers': _answersPayload(answers),
    });
  }

  /// 交卷。提交后不能看答案、不能改、不能重做。
  static Future<void> submitQuiz(
    int id, {
    required String name,
    required Map<int, String> answers,
  }) async {
    await _post('/api/quizzes/$id/submit', <String, dynamic>{
      'name': name,
      'answers': _answersPayload(answers),
    });
  }

  /// 离开太久 / 截屏：锁定这次作答。
  static Future<void> lockQuiz(
    int id, {
    required String name,
    required Map<int, String> answers,
    required String reason,
  }) async {
    await _post('/api/quizzes/$id/lock', <String, dynamic>{
      'name': name,
      'answers': _answersPayload(answers),
      'reason': reason,
    });
  }

  /// 清空重做：把这份作答彻底删掉，从头开始。
  static Future<void> restartQuiz(int id) async {
    await _post('/api/quizzes/$id/restart', const <String, dynamic>{});
  }

  /// 现场游戏：用设备通行证换一张短时票。
  /// 游戏服务器不保存设备通行证，只认这张票。
  static Future<GameTicket> gameTicket() async {
    final dynamic body = await _get('/api/game/ticket', cache: false);
    try {
      return GameTicket.fromJson(_asMap(body));
    } on FormatException {
      throw ApiException(tr('现场游戏暂时打不开，请稍后再试'));
    }
  }

  /// 直接问独立游戏服务器有没有进行中的游戏。
  /// 课堂页轮询失败时由调用方静默隐藏入口，不影响课堂内容。
  static Future<GameActiveInfo> gameActive({
    required String token,
    required String gameOrigin,
  }) async {
    final String base = _gameBase(gameOrigin);
    final http.Response response;
    try {
      response = await http
          .get(
            Uri.parse('$base/api/active'),
            headers: <String, String>{
              'accept': 'application/json',
              'authorization': 'Bearer $token',
            },
          )
          .timeout(const Duration(seconds: 8));
    } on TimeoutException {
      throw ApiException(tr('游戏服务器有点慢'), network: true);
    } catch (_) {
      throw ApiException(tr('连不上游戏服务器'), network: true);
    }
    return GameActiveInfo.fromJson(_asMap(_decode(response)));
  }

  /// 城市捉迷藏：问游戏服务器主持人有没有开房。
  /// 和现场游戏共用同一张设备票，失败时课堂页静默隐藏入口。
  static Future<HideActiveInfo> hideActive({
    required String token,
    required String gameOrigin,
  }) async {
    final String base = _gameBase(gameOrigin);
    final http.Response response;
    try {
      response = await http
          .get(
            Uri.parse('$base/api/hide/active'),
            headers: <String, String>{
              'accept': 'application/json',
              'authorization': 'Bearer $token',
            },
          )
          .timeout(const Duration(seconds: 8));
    } on TimeoutException {
      throw ApiException(tr('游戏服务器有点慢'), network: true);
    } catch (_) {
      throw ApiException(tr('连不上游戏服务器'), network: true);
    }
    return HideActiveInfo.fromJson(_asMap(_decode(response)));
  }

  /// 游戏服务器地址只允许 https；本机调试时放行 127.0.0.1 / localhost。
  static String _gameBase(String gameOrigin) {
    final Uri? origin = Uri.tryParse(gameOrigin);
    final bool localHttp =
        origin != null &&
        origin.scheme == 'http' &&
        (origin.host == '127.0.0.1' || origin.host == 'localhost');
    if (origin == null ||
        origin.host.isEmpty ||
        (origin.scheme != 'https' && !localHttp)) {
      throw ApiException(tr('现场游戏地址不合法'));
    }
    return gameOrigin.replaceAll(RegExp(r'/+$'), '');
  }

  /// 当前聚会；还没有安排时返回 null。
  static Future<MeetingInfo?> currentMeeting() async {
    try {
      return MeetingInfo.fromJson(_asMap(await _get('/api/meetings/current')));
    } on ApiException catch (error) {
      if (error.status == 404) return null;
      rethrow;
    }
  }
}
