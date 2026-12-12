import 'dart:async';

import 'package:flutter/material.dart';

import '../data/ai_consent.dart';
import '../data/api.dart';
import '../data/app_language.dart';
import '../data/bible_question.dart';
import '../data/bible_reference.dart';
import '../data/bible_search.dart';
import '../data/models.dart';
import '../data/xiaoqing_voice.dart';
import '../theme/app_theme.dart';
import '../widgets/ai_consent_dialog.dart';
import '../widgets/xiaoqing_mascot.dart';

class _LocalNavigation {
  const _LocalNavigation(this.target);

  /// null 表示识别到“打开页面”，但不知道打开哪一页。
  final String? target;
}

/// 本地“打开哪一个”的候选；标题直接从接口取，不猜。
class _OpenCandidate {
  const _OpenCandidate({required this.target, required this.label});

  final String target;
  final String label;
}

/// 用户没说清楚、但本地大概能猜到时，先把这个猜测发回去让用户确认，
/// 确认了再执行；不请求模型。
class _IntentGuess {
  const _IntentGuess({required this.label, required this.targets});

  /// 给用户看的一句话，例如“打开最新的课堂通知”。
  final String label;

  /// 确认后要落的页面（多数是一条资料，也可能是多个候选）。
  final List<String> targets;
}

/// 口语里经常“先说一个再反悔”。取最后一次取消之后的内容，
/// 这样“打开公告页，算了，打开课堂页”最终落到课堂页。
final RegExp _cancellationPattern = RegExp(
  r'(算了|别打开了|不要打开了|不打开了|不用打开了|不开了|不看了|别看了|不用看了|先不看了|不了|不要了|取消|取消吧|当我没说|还是算了|不用了)',
  caseSensitive: false,
);

String _withoutCancelledClauses(String text) {
  final Iterable<RegExpMatch> matches = _cancellationPattern.allMatches(text);
  if (matches.isEmpty) return text;
  return text.substring(matches.last.end);
}

/// 取消词后面只剩“吧/啊/谢谢”这类语气词，说明用户没有给新指令。
final RegExp _fillerOnlyPattern = RegExp(
  r'^[，,。.！!？?、\s]*(?:(?:吧|啊|呀|哇|哈|啦|嘛|呢|哦|噢|嗯|了|行|好|谢谢|谢了|辛苦了|ok|okay)[，,。.！!？?、\s]*)*$',
  caseSensitive: false,
);

/// 说错了会改口：“打开公告，不对，打开活动”以改口后的为准。
final RegExp _correctionPattern = RegExp(
  r'(?<!对)不对|(?<!是)不是|不不|噢不|哦不|说错了?|改口|改成|改为',
  caseSensitive: false,
);

String _afterCorrection(String text) {
  final Iterable<RegExpMatch> matches = _correctionPattern.allMatches(text);
  if (matches.isEmpty) return text;
  return text.substring(matches.last.end);
}

/// 确认猜测时的“是/不是”。只认整句，避免把“是不是”当成肯定。
final RegExp _affirmativePattern = RegExp(
  r'^(?:是|是的|是呀|是啊|对|对的|没错|就是|就是这样|是这个意思|嗯|嗯嗯|好|好的|可以|行|ok|okay|yes|y|yep)[!！。,.，?？~\s]*$',
  caseSensitive: false,
);

final RegExp _negativePattern = RegExp(
  r'^(?:不是|不是的|不是这个|不是这个意思|不对|不|没有|没|错|错了|不要|不用|no|n|nope)[!！。,.，?？~\s]*$',
  caseSensitive: false,
);

/// 不靠死记整句：动作词 + 页面词/页面名，各种口语说法都能落到同一个目标。
_LocalNavigation? _localNavigation(String text) {
  final String original = _withoutCancelledClauses(text).trim();
  final String raw = original.toLowerCase();
  if (raw.isEmpty) return null;
  final String compact = raw.replaceAll(RegExp(r'\s+'), '');
  final bool english = RegExp(r'[a-z]').hasMatch(raw);
  final String haystack = english ? raw : compact;

  // “搜一下/查查”本身就是去搜索页，不需要再带页面名。
  if (RegExp(
    r'^(?:帮我|给我|麻烦你?|你)?(?:搜一下|搜一搜|搜搜|搜索|查一下|查查|查找|找一下|找找)(?:一下)?[。.!！?？\s]*$',
  ).hasMatch(compact)) {
    return const _LocalNavigation('search');
  }

  final bool directVerb = RegExp(
    r'(打开|开一下|开下|开开|搞开|点开|开启|进入|进到|进去|进(?=(?:课堂|班级|课程|圣经|首页|主页|内容|小组|公告|通知|设置|搜索|讲道|系列|活动|作业|测验))|切到|切换到|切去|转到|转去|跳转|跳到|带我去|带我到|我要看|我想看|显示|展示|给我开|帮我开|给我打开|帮我打开|瞅瞅|瞧瞧|翻到|\bopen\b|\bgo\s+to\b|\btake\s+me\s+to\b|\bshow\s+me\b|\bswitch\s+to\b|\bjump\s+to\b)',
  ).hasMatch(haystack);
  const String goTargets =
      '首页|主页|内容|小组|圣经|课堂|搜索|通知|消息|设置|关于|公告|聚会|作业|测验|活动|讲道|系列';
  final bool goVerb =
      RegExp('(^|[^失])去($goTargets)').hasMatch(compact) ||
      RegExp('前往($goTargets)').hasMatch(compact) ||
      RegExp(
        '(^|[^想看收找得感遇做达料])到($goTargets)',
      ).hasMatch(compact);
  final bool pageWord = RegExp(
    r'(页面|页|界面|tab|标签|频道|板块|\bpage\b)',
  ).hasMatch(haystack);
  // “本周公告/最新公告”本身就是首页公告卡的标题，单独说也直接打开详情。
  final bool announcementTitle = RegExp(
    r'^(本周公告|最新公告)$',
  ).hasMatch(compact);
  final bool question = RegExp(
    r'(几点|什么时候|在哪|哪里|哪儿|什么|怎么|为什么|多少|谁|如何|有没有|是不是|\?|？|\bwhat\b|\bwhen\b|\bwhere\b|\bhow\b|\bwhich\b|\bwho\b|\bwhy\b)',
  ).hasMatch(raw);

  // 具体经卷章节：“打开以弗所书一章一节”直接落到那一节，而不是只停在圣经页。
  // 问句（“以弗所书1:1是什么意思”）不抢，留给后端解释。
  final BibleReference? parsedReference = BibleReference.parseSpoken(raw) ??
      BibleReference.parseNamed(raw);
  final BibleReference? reference = question && !directVerb
      ? null
      : parsedReference;
  if (reference != null) {
    return _LocalNavigation(
      'bible_ref:${reference.book.id}:${reference.chapter}'
      '${reference.verse == null ? '' : ':${reference.verse}'}',
    );
  }

  // 带关键词的搜索直接落到搜索页，并预填关键词；
  // “搜索页面/搜索怎么用”这种问页面本身的说法不抢。
  final RegExpMatch? searchMatch = RegExp(
    r'^(?:帮我|给我|麻烦你?|你)?(?:搜一下|搜一搜|搜搜|搜索|查一下|查查|查找|找一下|找找)(?:一下)?[：:，,\s]*(.+)$',
    caseSensitive: false,
  ).firstMatch(original);
  if (searchMatch != null) {
    final String query = searchMatch.group(1)!.trim();
    if (query.isNotEmpty &&
        !isScriptureLocationQuestion(original) &&
        !RegExp(r'^(页面|页|界面|功能|怎么用|怎么搜|在哪里?|在哪)$').hasMatch(query)) {
      return _LocalNavigation('search:${Uri.encodeComponent(query)}');
    }
  }

  // 读经位置已经存在本地；直接打开上次那章，不请求模型。
  final bool continueReading = RegExp(
    r'^(?:我)?(?:继续|接着)(?:读|看)(?:圣经|经文|经)?(?:吧|啊|呀|哦)?$|^(?:我)?上次(?:读到|看到)(?:哪(?:里|儿)?(?:了)?)?[？?]?$|^(?:我)?读到哪(?:里|儿)?(?:了)?[？?]?$',
  ).hasMatch(compact);
  if (continueReading) return const _LocalNavigation('bible_last');

  if (!directVerb && !goVerb && !pageWord && !announcementTitle) return null;
  if (!directVerb && question) return null;

  final List<(String, RegExp)> targets = <(String, RegExp)>[
    ('search', RegExp(r'(搜索|搜一下|查找|\bsearch\b)')),
    ('settings', RegExp(r'(设置|設定|\bsettings?\b)')),
    (
      'announcement',
      RegExp(r'(本周公告|最新公告|公告|\bannouncements?\b)'),
    ),
    (
      'notifications',
      RegExp(
        r'(通知中心|通知|消息|提醒|\bnotifications?\b|\bmessages?\b)',
      ),
    ),
    (
      'class',
      RegExp(
        r'(课堂|班级|课程|作业|测验|考试|活动|\bclass\b|\bhomework\b|\bquiz\b|\bevents?\b)',
      ),
    ),
    ('bible', RegExp(r'(圣经|\bbible\b)')),
    ('home', RegExp(r'(首页|主页|主界面|\bhome\b)')),
    (
      'content',
      RegExp(
        r'(内容|讲道|系列|视频|\bcontent\b|\bsermons?\b|\bseries\b|\bvideos?\b)',
      ),
    ),
    (
      'groups',
      RegExp(
        r'(小组|团契|群组|社群|聚会|祷告|讲员|关于|\bgroups?\b|\bmeetings?\b|\bprayer\b|\bspeakers?\b|\babout\b)',
      ),
    ),
  ];
  // 口语会先说要 A、再改口说 B；取句子里最后一个明确目标。
  int bestStart = -1;
  int bestEnd = -1;
  String? best;
  for (final (String target, RegExp pattern) in targets) {
    for (final RegExpMatch match in pattern.allMatches(haystack)) {
      if (match.start > bestStart ||
          (match.start == bestStart && match.end > bestEnd)) {
        bestStart = match.start;
        bestEnd = match.end;
        best = target;
      }
    }
  }
  return best == null
      ? const _LocalNavigation(null)
      : _LocalNavigation(best);
}

/// App 端先拦最明显的一类：问候、通用知识、写代码/翻译/闲聊等越界请求。
/// 返回 null 表示交给后端；后端还有一层完整规则，绕过 App 也拦得住。
String? _localAiReply(String text) {
  final String t = text.toLowerCase().trim();
  if (t.isEmpty) return null;
  const String blocked = '这个我帮不了。我只负责小组资料问答，不写代码、不写文章、不翻译、不闲聊，也不做作业/考试答案。你可以问小组聚会、主题或公告。';

  // “别只给标题，我要详细内容”是对上一轮的追问。
  // 如果句子里已经点名了通知/公告/活动等新主题，就按新问题处理，不能吞掉。
  final bool wantsDetail = RegExp(
    r'(详细|具体|详情|全文|展开|完整(内容|正文)?|正文|别只给|不要只给|别光给|不要光给|只看标题|光给个?标题|就给(?:个|一个)?标题|标题不够|内容呢|说清楚|多说点|详细点|具体点|详细一点|具体一点|说说看|讲讲|念一下|读一下|(?:都|到底)?(?:写|说|讲)了(?:些)?(?:什么|啥))',
  ).hasMatch(t);
  final bool detailHasTopic = RegExp(
    r'(通知|公告|活动|聚会|作业|测验|考试|讲道|视频|系列|课堂|小组|主题|经文|圣经|祷告|讲员|牧师|传道|同工)',
  ).hasMatch(t);
  if (wantsDetail && !detailHasTopic) {
    return tr(
      '想看哪一条的详细内容？告诉我「最新通知」或「最新公告」，我直接帮你打开。',
      'Which item do you want to see in full? Ask for the latest notice or announcement and I will open it for you.',
    );
  }

  final bool general = RegExp(
    r'量子|相对论|微积分|数学|物理|化学|生物|天文|宇宙|历史|政治|经济|哲学|心理|编程|代码|算法|人工智能|机器学习|股票|金融|医学|法律|星座|游戏|电影|音乐|体育|足球|篮球|天气|新闻|旅游|美食|减肥|健身|翻译|作文|小说|诗歌|作业答案|考试答案|\bquantum\b|\bphysics\b|\bchemistry\b|\bmath\b|\bhistory\b|\bpolitics\b|\beconomy\b|\bphilosophy\b|\bpsychology\b|\bprogramming\b|\bcode\b|\balgorithm\b|\bai\b|\bmachine learning\b|\bstock\b|\bfinance\b|\bmedical\b|\blegal\b|\bhoroscope\b|\bgame\b|\bmovie\b|\bmusic\b|\bsports?\b|\bweather\b|\bnews\b|\btravel\b|\bfood\b|\bdiet\b|\bfitness\b|\btranslation\b',
    caseSensitive: false,
  ).hasMatch(t);
  final bool misuse = RegExp(
    r'代码|编程|写程序|写个程序|函数|算法|bug|debug|python|javascript|typescript|java|sql|html|css|react|flutter|dart|写.*(作文|文章|小说|诗|邮件|报告|文案|论文)|翻译|润色|改写|聊天|笑话|故事|天气|新闻|股票|基金|彩票|作业答案|考试答案|gpt|chatgpt|\bcode\b|\bprogramming\b|\btranslate\b|\bjoke\b|\bstory\b|\bweather\b|\bstock\b',
    caseSensitive: false,
  ).hasMatch(t);
  if (general || misuse) {
    return tr(
      blocked,
      'I can only help with this group’s information. I don’t write code, translate, chat, or do homework/exam answers. Ask about meetings, the theme, or announcements.',
    );
  }

  final bool groupIntent = RegExp(
    r'小组的?(简介|介绍|名称|名字|是什么|在哪|多少人|有什么|活动|聚会|公告|通知|主题|课程|课堂|作业|测验|考试|带领|组织者|负责人|讲员|牧师|传道|同工|时间|几点|加入|邀请|二维码|祷告|圣经|讲道|系列|视频|单集|受洗|营会|地点|地址)|小组(里|中)?(有多少|多少人|几个人|人数|成员)|聚会|公告|通知|年度主题|主题经文|主题|经文|带领|地点|地址|线上|线下|受洗|洗礼|营会|课堂|作业|测验|考试|活动|讲道|讲员|牧师|传道|同工|系列|视频|单集|圣经|祷告|代祷|二维码|邀请|加入|组织者|负责人|最近.*(更新|内容|公告)|总结.*(内容|公告)|\bgroup\s+(info|information|introduction|name|meeting|announcement|theme|leader|members?|location|address|class|homework|quiz|prayer|bible)\b|\bmeeting\b|\bannouncement\b|\btheme\b|\bverse\b|\bleader\b|\blocation\b|\baddress\b|\bbaptism\b|\bretreat\b|\bclass\b|\bhomework\b|\bquiz\b|\bsermon\b|\bseries\b|\bbible\b|\bprayer\b|\borganizer\b|\bnext meeting\b|\brecent (update|content|announcement)',
    caseSensitive: false,
  ).hasMatch(t);
  if (groupIntent) return null;

  final bool greeting = RegExp(
    r'^(你好|您好|嗨|哈喽|在吗|在不在|早上好|上午好|中午好|下午好|晚上好|晚安|早安|谢谢|多谢|感谢|辛苦了|好的|好|嗯|哦|ok|okay|thanks|thank you|你是谁|你叫什么|你能做什么|你会什么|怎么用|帮助|hello|hi|hey|who are you|what can you do|help)[!！。,.，?？\s]*$',
    caseSensitive: false,
  ).hasMatch(t);
  if (greeting) {
    return tr(
      '你好，我是小青。我只负责小组资料：聚会时间/地点、年度主题、最新公告。你可以问「下次聚会在哪里？」',
      'Hi, I am Xiaoqing. I only help with this group’s meetings, annual theme, and latest announcement. Try “Where is the next meeting?”',
    );
  }

  final bool groupWord = RegExp(
    r'小组|团契|聚会|公告|通知|主题|经文|课堂|课程|作业|测验|考试|活动|讲道|讲员|系列|视频|单集|圣经|祷告|受洗|洗礼|营会|青椒味|qjw|\bgroup\b|\bmeeting\b|\bannouncement\b|\btheme\b|\bverse\b|\bclass\b|\bhomework\b|\bquiz\b|\bsermon\b|\bseries\b|\bbible\b|\bprayer\b',
    caseSensitive: false,
  ).hasMatch(t);
  if (groupWord) {
    return tr(
      blocked,
      'I can only help with this group’s information. I don’t write code, translate, chat, or do homework/exam answers. Ask about meetings, the theme, or announcements.',
    );
  }

  // “以弗所书讲什么”“诗篇23篇什么意思”是经文问题，不能因为句子短就当寒暄。
  if (BibleReference.mentionsBook(t)) return null;

  // 读经页里的“这一章/这节”本身就是经文问题，也不能因为短就当寒暄。
  if (RegExp(
    r'(这一章|这章|本章|这节|那节|本节|这几节|这段|经文|解经|注释|查经)',
  ).hasMatch(t)) {
    return null;
  }

  // 短句也可能是真问题（“耶稣是谁”“使徒信经是什么”），不能一律当寒暄。
  final bool shortQuestion = RegExp(
    r'(谁|什么|为什么|怎么|如何|哪|几|多少|是不是|吗|呢|？|\?|\bwho\b|\bwhat\b|\bwhy\b|\bhow\b|\bwhich\b)',
    caseSensitive: false,
  ).hasMatch(t);
  if (t.length <= 8 && !shortQuestion) {
    return tr(
      '你好，我是小青。我只负责小组资料：聚会时间/地点、年度主题、最新公告。你可以问「下次聚会在哪里？」',
      'Hi, I am Xiaoqing. I only help with this group’s meetings, annual theme, and latest announcement. Try “Where is the next meeting?”',
    );
  }

  return null;
}

/// 小青聊天。只在后台开启、配置 Key 并测试通过后才从顶栏打开。
class AiChatPage extends StatefulWidget {
  const AiChatPage({super.key, required this.surface, this.bibleRef});

  /// home / content / groups / bible，用来让后端知道用户从哪一页问的。
  final String surface;

  /// 读经页点选经节后带进来的位置；普通聊天为 null。
  final BibleReference? bibleRef;

  static Future<String?> show(
    BuildContext context,
    String surface, {
    BibleReference? bibleRef,
  }) {
    return showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (BuildContext _) =>
          AiChatPage(surface: surface, bibleRef: bibleRef),
    );
  }

  @override
  State<AiChatPage> createState() => _AiChatPageState();
}

class _ChatMessage {
  _ChatMessage({required this.text, required this.mine});

  String text;
  final bool mine;
}

class _AiChatPageState extends State<AiChatPage> {
  final TextEditingController _input = TextEditingController();
  final ScrollController _scroll = ScrollController();
  final List<_ChatMessage> _messages = <_ChatMessage>[];
  StreamSubscription<String>? _subscription;
  bool _sending = false;
  bool _hasDraft = false;
  int _voiceErrorTick = 0;
  String? _error;
  bool _aiConsentLoaded = false;
  bool _aiConsented = false;
  bool _aiModeChosen = false;
  int _localRun = 0;
  BibleReference? _bibleRef;
  // 小青回答里最后出现的经文；用户接着说“打开”时用它落页。
  BibleReference? _lastBibleRef;
  // 问的是“主祷文在几章几节”这类独立经文问题时，答案里的经节
  // 也应该成为下一轮的“这节/这章”上下文。
  bool _replaceBibleContextFromAnswer = false;
  String _lastDataQuery = '';
  // 最近两轮资料问题；用户连着问通知、活动后只说“打开”，两类都要列出。
  List<String> _recentDataQueries = <String>[];
  List<_OpenCandidate> _pendingOpenCandidates = <_OpenCandidate>[];
  // 等用户确认“你是这个意思吗？”时保存猜测；确认前不请求模型。
  _IntentGuess? _pendingGuess;

  bool get _hasDataContext =>
      _lastDataQuery.isNotEmpty || _recentDataQueries.isNotEmpty;

  /// 朗读默认关闭；第一次打开前说明会把回答文字发给微软在线语音。
  Future<void> _toggleVoice() async {
    if (XiaoqingVoice.instance.enabled) {
      await XiaoqingVoice.instance.setEnabled(false);
      return;
    }
    final bool? allow = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(tr('打开朗读？', 'Turn on read-aloud?')),
        content: Text(
          tr(
            '朗读使用微软 Edge 在线语音合成，回答文字会发送给该服务用于生成语音。打开后可以随时在聊天页关闭。',
            'Read-aloud uses Microsoft Edge online speech synthesis. Answer text is sent to that service to generate audio. You can turn it off at any time in the chat.',
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(tr('取消', 'Cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(tr('打开朗读', 'Turn on')),
          ),
        ],
      ),
    );
    if (allow == true && mounted) {
      await XiaoqingVoice.instance.setEnabled(true);
    }
  }

  /// 朗读失败只在第一次弹一下提示，不骚扰。
  void _onVoiceChanged() {
    final int tick = XiaoqingVoice.instance.errorTick;
    if (tick == _voiceErrorTick || !mounted) return;
    _voiceErrorTick = tick;
    final String? detail = XiaoqingVoice.instance.lastError;
    final String brief = detail == null || detail.isEmpty
        ? ''
        : '：${detail.length > 60 ? '${detail.substring(0, 60)}…' : detail}';
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(tr('朗读暂时用不了$brief'))),
    );
  }

  /// 输入框里有字就让它看着输入框，不请求模型。
  void _onDraftChanged() {
    final bool has = _input.text.trim().isNotEmpty;
    if (has != _hasDraft && mounted) setState(() => _hasDraft = has);
  }

  /// 小青当前该做什么动作。
  XiaoqingMood get _headerMood {
    if (_sending) {
      final bool streaming =
          _messages.isNotEmpty && _messages.last.text.trim().isNotEmpty;
      return streaming ? XiaoqingMood.replying : XiaoqingMood.thinking;
    }
    if (_hasDraft) return XiaoqingMood.typing;
    return XiaoqingMood.idle;
  }

  @override
  void initState() {
    super.initState();
    _input.addListener(_onDraftChanged);
    _bibleRef = widget.bibleRef;
    _lastBibleRef = widget.bibleRef;
    unawaited(XiaoqingVoice.instance.load());
    XiaoqingVoice.instance.addListener(_onVoiceChanged);
    _messages.add(
      _ChatMessage(
        mine: false,
        text: _bibleRef == null
            ? tr(
                '我是小青，可以帮你查聚会、公告、课堂通知、活动和年度主题。',
                'I am Xiaqing. I can help with this group’s meetings, announcements, class notices, events, and annual theme.',
              )
            : tr(
                '我是小青。你可以问我这处经文的意思，我会先查公开的中文查经资料。',
                'I am Xiaqing. Ask what this passage means; I will check the public Chinese commentary first.',
              ),
      ),
    );
  }

  @override
  void dispose() {
    _subscription?.cancel();
    XiaoqingVoice.instance.removeListener(_onVoiceChanged);
    unawaited(XiaoqingVoice.instance.stop());
    _input.removeListener(_onDraftChanged);
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  String get _surfaceLabel {
    switch (widget.surface) {
      case 'home':
        return tr('首页', 'Home');
      case 'content':
        return tr('内容', 'Content');
      case 'groups':
        return tr('小组', 'Group');
      case 'bible':
        return tr('圣经', 'Bible');
      default:
        return tr('小组', 'Group');
    }
  }

  List<String> get _quickPrompts {
    if (_bibleRef != null) {
      final BibleReference ref = _bibleRef!;
      if (ref.verse != null) {
        return <String>[
          tr('这节经文是什么意思？', 'What does this verse mean?'),
          tr('这一章在讲什么？', 'What is this chapter about?'),
        ];
      }
      return <String>[
        tr('这一章在讲什么？', 'What is this chapter about?'),
        tr('这一章的关键信息是什么？', 'What are the key points of this chapter?'),
      ];
    }
    switch (widget.surface) {
      case 'groups':
        return <String>[
          tr('下次聚会在哪里？', 'Where is the next meeting?'),
          tr('小组的年度主题是什么？', 'What is the group theme this year?'),
        ];
      case 'content':
        return <String>[
          tr('最近更新了什么内容？', 'What was updated recently?'),
          tr('帮我总结最近的内容。', 'Summarize the recent content.'),
        ];
      case 'bible':
        return <String>[
          tr('最近有什么小组通知？', 'Any recent group announcements?'),
          tr('下次聚会是什么时候？', 'When is the next meeting?'),
        ];
      default:
        return <String>[
          tr('下次聚会是什么时候？', 'When is the next meeting?'),
          tr('最近有什么公告？', 'Any recent announcements?'),
        ];
    }
  }

  void _scrollToEnd() {
    if (!_scroll.hasClients) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
      );
    });
  }

  /// 本地拦截/问候/固定模板也走同样的“思考一下再逐字出现”，
  /// 不然用户一眼就能看出哪些请求没经过模型。
  Future<void> _showLocalReply(String text, String reply) async {
    setState(() => _messages.add(_ChatMessage(text: text, mine: true)));
    await _showAssistantReply(reply);
  }

  /// 只追加小青这一条（用户的话已经显示过了）。
  Future<void> _showAssistantReply(String reply) async {
    final int run = ++_localRun;
    unawaited(XiaoqingVoice.instance.stop());
    setState(() {
      _error = null;
      _sending = true;
      _messages.add(_ChatMessage(text: '', mine: false));
    });
    _scrollToEnd();

    await Future<void>.delayed(const Duration(milliseconds: 600));
    if (!mounted || !_sending || run != _localRun) return;

    final List<int> runes = reply.runes.toList();
    final int chunkSize = runes.length > 120 ? 4 : 2;
    final int chunks = (runes.length / chunkSize).ceil();
    final int duration = (runes.length * 26).clamp(450, 2200).toInt();
    final int interval = chunks > 1
        ? (duration / chunks).round().clamp(16, 55).toInt()
        : 0;

    for (int index = 0; index < runes.length; index += chunkSize) {
      if (!mounted || !_sending || run != _localRun) return;
      final int end = index + chunkSize < runes.length
          ? index + chunkSize
          : runes.length;
      final String piece = String.fromCharCodes(runes.sublist(index, end));
      setState(() => _messages.last.text += piece);
      XiaoqingVoice.instance.feed(piece);
      _scrollToEnd();
      if (interval > 0 && end < runes.length) {
        await Future<void>.delayed(Duration(milliseconds: interval));
      }
    }

    if (!mounted || run != _localRun) return;
    XiaoqingVoice.instance.finish();
    _rememberAnswerBibleRef(_messages.last.text);
    setState(() => _sending = false);
    // “是/不是”现在是气泡的一部分，回答结束后要滚到底把它露出来。
    _scrollToEnd();
  }

  /// 用户问“这句经文在几章几节”时，先在本地全文里找引文；
  /// 找到就直接回答出处，不把整句话送进站内搜索，也不消耗模型次数。
  Future<String?> _scriptureQuoteAnswer(String text) async {
    if (!isScriptureLocationQuestion(text)) return null;
    final String? quote = scriptureQuoteFromQuestion(text);
    if (quote == null) return null;

    final bool english = RegExp(r'[A-Za-z]').hasMatch(quote);
    BibleSearchResults results;
    try {
      results = await BibleSearch.search(quote, english: english, limit: 3);
    } catch (_) {
      // 经文资源读取失败时退回原来的搜索/模型流程，不把聊天卡住。
      return null;
    }
    if (results.isEmpty) return null;

    final BibleVerseHit hit = results.hits.first;
    final String reference = hit.reference(english);
    return english
        ? 'That verse is $reference: ${hit.text}'
        : '这节经文在《${hit.book.name}》${hit.chapter}:${hit.verse}：\n${hit.text}';
  }

  /// 把回答里的第一处经文记成“刚才那节”。
  /// 只有独立的经文知识问题才顺带替换“正在问”的上下文；
  /// 解经回答里引用的交叉经文不应覆盖用户正在读的那一处。
  void _rememberAnswerBibleRef(String answer) {
    final BibleReference? reference = BibleReference.parse(answer);
    _lastBibleRef = reference;
    if (_replaceBibleContextFromAnswer && reference != null) {
      _bibleRef = reference;
    }
    _replaceBibleContextFromAnswer = false;
  }

  /// 不依赖小青某一句固定说法：从上一轮问题本身判断用户刚才问的是哪类资料。
  /// 按出现顺序返回所有类别；只有一类时可以直接打开，多类时用来列候选。
  List<String> _dataTopicTargets(String text) {
    final String t = text.toLowerCase();
    final List<(int, String)> matches = <(int, String)>[];
    void add(RegExp pattern, String target) {
      for (final RegExpMatch match in pattern.allMatches(t)) {
        matches.add((match.start, target));
      }
    }

    add(RegExp(r'(通知|notices?)'), 'latest_notice');
    add(RegExp(r'(公告|announcements?)'), 'announcement');
    add(RegExp(r'(活动|events?)'), 'latest_event');
    add(RegExp(r'(作业|homeworks?)'), 'latest_homework');
    add(RegExp(r'(测验|考试|quizzes?|exams?)'), 'latest_quiz');
    if (matches.isEmpty) return const <String>[];
    matches.sort(
      ((int, String) a, (int, String) b) => a.$1.compareTo(b.$1),
    );
    final List<String> targets = <String>[];
    for (final (int _, String target) in matches) {
      if (!targets.contains(target)) targets.add(target);
    }
    return targets;
  }

  String? _dataTopicTarget(String text) {
    final List<String> targets = _dataTopicTargets(text);
    return targets.isEmpty ? null : targets.first;
  }

  bool _wantsDetail(String text) => RegExp(
    r'(详细|具体|详情|全文|展开|完整(内容|正文)?|正文|别只给|不要只给|别光给|不要光给|只看标题|光给个?标题|就给(?:个|一个)?标题|标题不够|内容呢|说清楚|多说点|详细点|具体点|详细一点|具体一点|说说看|讲讲|念一下|读一下|(?:都|到底)?(?:写|说|讲)了(?:些)?(?:什么|啥))',
  ).hasMatch(text);

  bool _isBareOpenCommand(String text) => RegExp(
    r'^[，,。.！!？?、\s]*(?:(?:请|麻烦你?|你|帮我|给我|我要?|我想?|那就|那|就|行|好|嗯|可以|能不能|可不可以|能)\s*[，,]?\s*)*'
    r'(?:打开|开一下|开下|开开|点开|进入|进|跳到|跳去|去|到|看一下|看下|看看|瞧瞧|瞅瞅|瞄一眼|切到|切换到|转到|带我去|带我到)\s*'
    r'(?:一下|吧|啊|呀|呢|吗|嘛|啦|哈|看看|瞧瞧|瞅瞅|页面|页|详情|对应的页面|对应页面|对应的内容|对应内容)?'
    r'[。.!！?？~\s]*$',
    caseSensitive: false,
  ).hasMatch(text.trim());

  /// “打开这节/打开刚才那章”是明确指向上一轮回答里的经文，
  /// 不是“打开哪个页面”。
  bool _isBibleFollowUp(String text) => RegExp(
    r'^(?:请|麻烦你?|你|帮我|给我)?(?:打开|开一下|开下|看看|看下|读一下|读读|翻到|跳到|去)(?:一下|吧|啊|呀)?[，,\s]*(?:刚才|刚刚)?(?:那|这)?(?:一)?(?:节|章|段|处|经文|经节)(?:经文)?(?:吧|啊|呀|呢)?[。.!！?？\s]*$',
    caseSensitive: false,
  ).hasMatch(text.trim());

  String _bibleTarget(BibleReference reference) {
    final String verse = reference.verse == null ? '' : ':${reference.verse}';
    return 'bible_ref:${reference.book.id}:${reference.chapter}$verse';
  }

  int? _choiceIndex(String text) {
    final String t = text.toLowerCase().replaceAll(RegExp(r'\s+'), '');
    if (RegExp(
      r'(第一个|第1个|第一|第1|选1|选一|^1[.。]?$|^一[.。]?$)',
    ).hasMatch(t)) {
      return 0;
    }
    if (RegExp(
      r'(第二个|第2个|第二|第2|选2|选二|^2[.。]?$|^二[.。]?$)',
    ).hasMatch(t)) {
      return 1;
    }
    if (RegExp(
      r'(第三个|第3个|第三|第3|选3|选三|^3[.。]?$|^三[.。]?$)',
    ).hasMatch(t)) {
      return 2;
    }
    if (RegExp(
      r'(第四个|第4个|第四|第4|选4|选四|^4[.。]?$|^四[.。]?$)',
    ).hasMatch(t)) {
      return 3;
    }
    if (RegExp(
      r'(第五个|第5个|第五|第5|选5|选五|^5[.。]?$|^五[.。]?$)',
    ).hasMatch(t)) {
      return 4;
    }
    return null;
  }

  bool _isLastChoice(String text) => RegExp(
    r'(最后一个|最后那个|最后这条|后面那个|后一个|后面的|就最后|最后的)',
  ).hasMatch(text);

  bool _isAffirmative(String text) => _affirmativePattern.hasMatch(text.trim());

  bool _isNegative(String text) => _negativePattern.hasMatch(text.trim());

  /// “打开它/打开这个/刚才那条”指的是刚聊过的那类资料。
  bool _refersToIt(String text) => RegExp(
    r'(它|这个|那个|这条|那条|这篇|那篇|这一条|那一条|刚才(那条|那个|说的)?|上面(那条|那个|说的)?|对应的?(那条|那个|内容|页面)?)',
  ).hasMatch(text);

  bool _hasPageWord(String text) => RegExp(
    r'(页面|页|中心|首页|主页|板块|频道|tab|标签|界面|\bpage\b)',
    caseSensitive: false,
  ).hasMatch(text);

  bool _hasOpenVerb(String text) => RegExp(
    r'(打开|开一下|开下|开开|点开|进入|进到|进去|切到|切换到|转到|转去|跳转|跳到|带我去|带我到|我要看|我想看|显示|展示|给我开|帮我开|看一下|看下|看看|瞧瞧|瞅瞅|瞄一眼|翻到|翻一下|调出|打开看看|\bopen\b|\bgo\s+to\b|\btake\s+me\s+to\b|\bshow\s+me\b)',
    caseSensitive: false,
  ).hasMatch(text);

  /// 读经页选中经节后问“这节/这章/解释”时，不能被本地的
  /// “打开圣经页”猜测截走；这类问题要交给注释库。
  bool _isBibleCommentaryQuestion(String text) {
    final bool bibleIntent = RegExp(
      r'(意思|解释|含义|讲什么|在讲|说什么|怎么理解|如何理解|背景|注释|解经|这节|这句|这段|这几节|这一章|这章|本章|\bmean\b|\bexplain\b|\binterpret\b|\bcommentary\b|\bverse\b|\bpassage\b)',
      caseSensitive: false,
    ).hasMatch(text);
    if (!bibleIntent) return false;
    if (_bibleRefFor(text) != null) return true;
    // 没有选中经节时，明确的“这节/这章”也不该被猜成“打开圣经页”；
    // 不把单独出现的“经文/查经”算进来，避免抢走“主题经文”“查经班几点”。
    return RegExp(
      r'(解经|注释|这节|这章|这一章|本章|这句|这段|这几节)',
    ).hasMatch(text);
  }

  /// 圣经/信经常识问题。它不是在问“打开哪个页面”，不能被本地导航猜走。
  bool _isBibleKnowledgeQuestion(String text) {
    final String t = text.toLowerCase();
    final bool named = RegExp(
      r'(主祷文|主导文|天主经|使徒信经|识图信经|使图信经|尼西亚信经|迦克墩信经|十条诫命|十诫|八福|爱的篇章|爱的真谛|登山宝训|诗篇\s*23|圣经|经文|旧约|新约|耶和华|耶稣|基督|圣灵|三位一体|福音|使徒|先知|摩西|大卫|亚伯拉罕|保罗|彼得|马利亚|\bbible\b|\bgospel\b|\bcreed\b|\bjesus\b|\bchrist\b)',
    ).hasMatch(t);
    if (!named) return false;
    final bool asks = RegExp(
      r'(几章几节|第几章|第几节|哪一章|哪一节|哪章|哪节|哪卷|出处|记载|是什么|什么意思|讲什么|在讲|解释|为什么|是谁|知不知道|知道吗|在哪|哪里|多少卷|区别|不同|\bwhat\b|\bwhich\b|\bwhere\b|\bwho\b|\bwhy\b|\bhow\b|\bmean\b|\bexplain\b)',
      caseSensitive: false,
    ).hasMatch(t);
    final bool specificText = RegExp(
      r'(主祷文|主导文|天主经|使徒信经|识图信经|使图信经|尼西亚信经|迦克墩信经|十条诫命|十诫|八福|爱的篇章|爱的真谛|登山宝训)',
    ).hasMatch(t);
    if (!asks && !specificText) return false;
    final bool groupOnly = RegExp(
      r'(小组|年度主题|主题经文|聚会|讲员|公告|通知|课堂|作业|受洗|营会|二维码)',
    ).hasMatch(t);
    return !groupOnly || specificText;
  }

  /// 这些消息跳过本地“打开某页”的猜测，交给圣经常识/注释库；
  /// 但“打开主祷文”这类明确导航仍要先走页面跳转。
  bool _shouldSkipLocalIntents(String text) {
    // “打开这节/打开刚才那章”虽然也含“这节”，但它是明确的打开动作，
    // 不能因为像解经问题就交给模型。
    if (_isBibleFollowUp(text)) return false;
    if (_isBibleCommentaryQuestion(text)) return true;
    if (_isBibleKnowledgeQuestion(text) && !_hasOpenVerb(text)) return true;
    return false;
  }

  /// 信经/要理问答不是圣经章节，不能假装跳到某一章。
  String? _nonBibleNamedText(String text) {
    final RegExpMatch? match = RegExp(
      r'(使徒信经|识图信经|使图信经|尼西亚信经|迦克墩信经|海德堡要理问答|威斯敏斯特小要理问答)',
    ).firstMatch(text);
    if (match == null) return null;
    return match.group(1)!.replaceAll('识图', '使徒').replaceAll('使图', '使徒');
  }

  /// 本地“猜一个意思”：完全没点明资料主题、也没走页面导航的模糊说法，
  /// 先猜一个最可能的，再让用户确认；不请求模型。
  _IntentGuess? _guessIntent(String text) {
    final String t = text.toLowerCase().trim();
    if (t.isEmpty) return null;
    if (_isBibleCommentaryQuestion(text)) return null;
    // 已经点明了具体资料或页面，就不算“不确定”，交给前面的分支。
    if (_dataTopicTargets(text).isNotEmpty) return null;

    _IntentGuess make(String label, List<String> targets) =>
        _IntentGuess(label: label, targets: targets);

    if (RegExp(r'(经文|读经|灵修|圣经|\bbible\b)').hasMatch(t)) {
      return make(
        tr('打开圣经页', 'open the Bible page'),
        <String>['bible'],
      );
    }
    if (RegExp(
      r'(聚会|礼拜|崇拜|主日|查经|团契|\bmeeting\b|\bworship\b|\bservice\b)',
    ).hasMatch(t)) {
      return make(
        tr('打开小组页（聚会时间、地点都在那里）', 'open the group page for meeting details'),
        <String>['groups'],
      );
    }
    if (RegExp(r'(讲员|牧师|传道|同工|带领人|负责人)').hasMatch(t)) {
      return make(
        tr('打开小组页（负责人/讲员信息）', 'open the group page for leader info'),
        <String>['groups'],
      );
    }
    if (RegExp(r'(老师|班里|班级|课上|课堂).{0,8}(说|通知|消息|讲|布置|提)')
            .hasMatch(t) ||
        RegExp(r'(通知|消息|作业).{0,6}(老师|班里|班级)').hasMatch(t)) {
      return make(
        tr('打开最新的课堂通知', 'open the latest class notice'),
        <String>['latest_notice'],
      );
    }
    if (RegExp(r'(要交|交什么|交啥|截止|ddl|deadline|还没交|没交)')
        .hasMatch(t)) {
      return make(
        tr('打开最新的作业', 'open the latest homework'),
        <String>['latest_homework'],
      );
    }
    if (RegExp(r'(安排|日程|计划|流程|这周|本周|下周|周末)').hasMatch(t)) {
      return make(
        tr('看看最近的活动安排', 'check the latest events'),
        <String>['latest_event'],
      );
    }
    if (RegExp(
      r'(新鲜事|新鲜事儿|动态|最近的事|最近咋样|最近怎么样|最近如何|有什么新的|有啥新的|新消息|有什么消息|更新了?啥|最近有啥|最近有什么|最近都有什么)',
    ).hasMatch(t)) {
      return make(
        tr('看看最近的通知和公告', 'check the latest notice and announcement'),
        <String>['latest_notice', 'announcement'],
      );
    }
    if (RegExp(r'(二维码|怎么加|加入|进群|加群|群聊|怎么进)')
        .hasMatch(t)) {
      return make(
        tr('打开小组页', 'open the group page'),
        <String>['groups'],
      );
    }
    if (RegExp(r'(祷告|代祷|守望)').hasMatch(t)) {
      return make(
        tr('打开小组页（祷告安排在那里）', 'open the group page for prayer'),
        <String>['groups'],
      );
    }
    if (RegExp(r'(在哪|哪里|地址|地点|几点|什么时候)').hasMatch(t)) {
      return make(
        tr('看看下次聚会的时间地点', 'check the next meeting time and place'),
        <String>['groups'],
      );
    }
    if (_hasDataContext &&
        RegExp(r'(那个呢|还有呢|然后呢|别的呢|其他的呢|还有吗|就这些|继续|往下)')
            .hasMatch(t)) {
      final List<String> topics = <String>[];
      final List<String> queries = _recentDataQueries.isEmpty
          ? <String>[_lastDataQuery]
          : _recentDataQueries;
      for (final String query in queries) {
        for (final String target in _dataTopicTargets(query)) {
          if (!topics.contains(target)) topics.add(target);
        }
      }
      if (topics.isNotEmpty) {
        return make(
          tr('接着看刚才那几类资料', 'continue with what we just discussed'),
          topics,
        );
      }
    }
    return null;
  }

  String _guessPrompt(_IntentGuess guess) {
    return tr(
      '你是这个意思吗？“${guess.label}”\n如果是，回“是”；不是的话，回“不是”，我再问你。',
      'Did you mean “${guess.label}”?\nReply “Yes” if so, or “No” and I will ask again.',
    );
  }

  ClassEventSummary? _nextEvent(List<ClassEventSummary> events) {
    ClassEventSummary? chosen;
    for (final ClassEventSummary event in events) {
      if (event.startsAt == null || event.hasEnded) continue;
      if (chosen == null || event.startsAt!.isBefore(chosen.startsAt!)) {
        chosen = event;
      }
    }
    return chosen ?? (events.isEmpty ? null : events.first);
  }

  /// 为用户刚才问到的每一类资料取一条最新内容，标题直接来自接口。
  Future<List<_OpenCandidate>> _buildOpenCandidates({
    String? query,
    List<String>? targets,
  }) async {
    final List<_OpenCandidate> candidates = <_OpenCandidate>[];
    final Set<String> wanted = <String>{};
    if (targets != null) {
      wanted.addAll(targets);
    } else {
      final List<String> queries = query != null && query.trim().isNotEmpty
          ? <String>[query]
          : (_recentDataQueries.isEmpty
                ? <String>[_lastDataQuery]
                : _recentDataQueries);
      for (final String one in queries) {
        wanted.addAll(_dataTopicTargets(one));
      }
    }
    for (final String target in wanted) {
      try {
        if (target == 'latest_notice') {
          final List<ClassNotice> notices = await Api.notices();
          if (notices.isNotEmpty) {
            final String title = notices.first.title;
            candidates.add(
              _OpenCandidate(
                target: target,
                label: tr(
                  '最新课堂通知《$title》',
                  'Latest class notice “$title”',
                ),
              ),
            );
          }
        } else if (target == 'announcement') {
          final HomeData home = await Api.home();
          final AnnouncementBrief? latest = home.announcement;
          if (latest != null && latest.id > 0) {
            candidates.add(
              _OpenCandidate(
                target: target,
                label: tr(
                  '最新公告《${latest.title}》',
                  'Latest announcement “${latest.title}”',
                ),
              ),
            );
          }
        } else if (target == 'latest_event') {
          final List<ClassEventSummary> events = await Api.events();
          final ClassEventSummary? event = _nextEvent(events);
          if (event != null) {
            candidates.add(
              _OpenCandidate(
                target: target,
                label: tr('活动《${event.title}》', 'Event “${event.title}”'),
              ),
            );
          }
        } else if (target == 'latest_homework') {
          final List<HomeworkSummary> homeworks = await Api.homeworks();
          if (homeworks.isNotEmpty) {
            final String title = homeworks.first.title;
            candidates.add(
              _OpenCandidate(
                target: target,
                label: tr('作业《$title》', 'Homework “$title”'),
              ),
            );
          }
        } else if (target == 'latest_quiz') {
          final List<QuizSummary> quizzes = await Api.quizzes();
          if (quizzes.isNotEmpty) {
            final String title = quizzes.first.title;
            candidates.add(
              _OpenCandidate(
                target: target,
                label: tr('测验《$title》', 'Quiz “$title”'),
              ),
            );
          }
        }
      } catch (_) {
        // 某一类暂时取不到，不影响其他候选。
      }
    }
    return candidates;
  }

  String _candidatePrompt(List<_OpenCandidate> candidates, {String? intro}) {
    final StringBuffer buffer = StringBuffer(
      intro ?? tr('你想打开哪一个？', 'Which one do you want to open?'),
    );
    for (int i = 0; i < candidates.length; i++) {
      buffer.write('\n${i + 1}. ${candidates[i].label}');
    }
    buffer.write(
      tr(
        '\n直接回序号，也可以说“通知/活动”。',
        '\nReply with the number, or say the item name.',
      ),
    );
    return buffer.toString();
  }

  void _openCandidate(_OpenCandidate candidate) {
    if (!mounted) return;
    _pendingOpenCandidates = <_OpenCandidate>[];
    Navigator.of(context).pop(candidate.target);
  }

  /// 用户确认“是”之后执行猜测；全部在本地完成，不请求模型。
  Future<void> _acceptGuess(_IntentGuess guess) async {
    if (!mounted) return;
    if (guess.targets.length == 1) {
      Navigator.of(context).pop(guess.targets.first);
      return;
    }
    final List<_OpenCandidate> candidates = await _buildOpenCandidates(
      targets: guess.targets,
    );
    if (!mounted) return;
    if (candidates.isEmpty) {
      await _showAssistantReply(
        tr(
          '这几条暂时打不开，你可以先去课堂页看看。',
          'Those are not available right now. You can open the class page.',
        ),
      );
      return;
    }
    if (candidates.length == 1) {
      _openCandidate(candidates.first);
      return;
    }
    _pendingOpenCandidates = candidates;
    await _showAssistantReply(_candidatePrompt(candidates));
  }

  /// 处理“打开啊 / 别只给标题 / 打开第二个”这类追问。
  /// 只有一条候选就打开；有多条就本地列出来问，不默认第一个。
  Future<bool> _handleContextOpen(String command, String display) async {
    String text = command.trim();
    if (text.isEmpty) return false;

    // 改口：“打开公告，不对，打开活动”以改口后的内容为准。
    if (_correctionPattern.hasMatch(text)) {
      text = _afterCorrection(text).trim();
      if (text.isEmpty) return false;
    }

    if (_isBibleCommentaryQuestion(text) && !_isBibleFollowUp(text)) {
      return false;
    }

    // 接着说“打开/打开这节/打开刚才那章”：落到上一轮回答提到的经文，
    // 不要拿它去和公告、作业等数据候选混在一起猜。
    final BibleReference? lastBible = _lastBibleRef;
    if (lastBible != null) {
      final bool followUp = _isBibleFollowUp(text);
      final bool bareOpen = _isBareOpenCommand(text);
      if (followUp || (bareOpen && !_hasDataContext)) {
        final bool chapterOnly = RegExp(
          r'(这一章|这章|本章|整章|全章|那章|刚才那章)',
        ).hasMatch(text);
        final BibleReference target = chapterOnly
            ? BibleReference(
                book: lastBible.book,
                chapter: lastBible.chapter,
              )
            : lastBible;
        Navigator.of(context).pop(_bibleTarget(target));
        return true;
      }
    }

    final bool detail = _wantsDetail(text);
    final bool wantsOpen = _hasOpenVerb(text);
    // “打开它/打开这个”这种代词，只要刚才聊过资料，就当作裸“打开”。
    final bool bare =
        _isBareOpenCommand(text) || (wantsOpen && _refersToIt(text));
    final int? choice = _choiceIndex(text);

    if (_isLastChoice(text) && _hasDataContext) {
      final List<_OpenCandidate> candidates = await _buildOpenCandidates();
      if (!mounted) return false;
      if (candidates.isNotEmpty) {
        _openCandidate(candidates.last);
        return true;
      }
    }

    if (choice != null && _hasDataContext) {
      final List<_OpenCandidate> candidates = await _buildOpenCandidates();
      if (!mounted) return false;
      if (choice >= 0 && choice < candidates.length) {
        _openCandidate(candidates[choice]);
        return true;
      }
    }

    // 一句话里点了两类资料，又说了“打开”：不猜，直接向用户列出来。
    final List<String> explicitTopics = _dataTopicTargets(text);
    if (explicitTopics.length > 1) {
      if (!wantsOpen) return false;
      final List<_OpenCandidate> candidates = await _buildOpenCandidates(
        query: text,
      );
      if (!mounted) return false;
      if (candidates.isEmpty) {
        await _showLocalReply(
          display,
          tr(
            '刚才那几条的详情暂时打不开，你可以先去课堂页看看。',
            'Those details are not available right now. You can open the class page.',
          ),
        );
        return true;
      }
      if (candidates.length == 1) {
        _openCandidate(candidates.first);
        return true;
      }
      _pendingOpenCandidates = candidates;
      await _showLocalReply(display, _candidatePrompt(candidates));
      return true;
    }
    // 只点了一类资料：说了“打开”或“详细”就开那一条；
    // 但“通知中心/公告页”这种明确页面词还是交给页面导航。
    final String? explicitTopic = explicitTopics.isEmpty
        ? null
        : explicitTopics.first;
    if (explicitTopic != null && !_hasPageWord(text) && (detail || wantsOpen)) {
      if (detail || _hasDataContext) {
        final List<_OpenCandidate> candidates = await _buildOpenCandidates(
          query: text,
        );
        if (!mounted) return false;
        for (final _OpenCandidate candidate in candidates) {
          if (candidate.target == explicitTopic) {
            _openCandidate(candidate);
            return true;
          }
        }
        if (_hasDataContext) return false;
      }
      if (detail) {
        _openCandidate(
          _OpenCandidate(target: explicitTopic, label: explicitTopic),
        );
        return true;
      }
      return false;
    }
    if (!bare && !detail) return false;
    if (_hasPageWord(text) && !bare) return false;
    if (RegExp(
      r'(课堂|小组|首页|主页|搜索|设置|圣经|聚会|礼拜|崇拜|讲道|系列|视频)',
      caseSensitive: false,
    ).hasMatch(text)) {
      return false;
    }
    // 没点名具体主题时，如果能从“老师/要交/安排”这类词猜到一个大概，
    // 先本地确认，比直接丢给模型或干巴巴列候选更贴近用户意思。
    final _IntentGuess? guess = _guessIntent(text);
    if (guess != null) {
      _pendingGuess = guess;
      await _showLocalReply(display, _guessPrompt(guess));
      return true;
    }

    if (!_hasDataContext) {
      if (detail) {
        await _showLocalReply(
          display,
          tr(
            '你想看哪一条的详细内容？先问“最新通知”或“最新公告”，我再帮你打开。',
            'Which item do you want in full? Ask for the latest notice or announcement first, and I will open it.',
          ),
        );
        return true;
      }
      return false;
    }
    final List<_OpenCandidate> candidates = await _buildOpenCandidates();
    if (!mounted) return false;
    if (candidates.isEmpty) {
      await _showLocalReply(
        display,
        tr(
          '刚才那几条的详情暂时打不开，你可以先去课堂页看看。',
          'Those details are not available right now. You can open the class page.',
        ),
      );
      return true;
    }
    if (candidates.length == 1) {
      _openCandidate(candidates.first);
      return true;
    }
    _pendingOpenCandidates = candidates;
    await _showLocalReply(display, _candidatePrompt(candidates));
    return true;
  }

  /// 这条消息该带哪个经卷位置：优先用户刚打出来的经文引用，
  /// 否则用读经页选中的经节；只在问“这节/这章/解释”等解经意图时带上。
  BibleReference? _bibleRefFor(String text) {
    final BibleReference? typed = BibleReference.parse(text);
    if (typed != null) return typed;
    final BibleReference? base = _bibleRef;
    if (base == null) return null;
    final bool intent = RegExp(
      r'(经文|这节|那节|本节|这句|这段|这几节|这一章|这章|本章|整章|全章|解释|意思|含义|讲什么|说什么|背景|解经|注释|查经|\bmean\b|\bexplain\b|\binterpret\b|\bcommentary\b|\bverse\b|\bpassage\b)',
      caseSensitive: false,
    ).hasMatch(text);
    if (!intent) return null;
    if (RegExp(r'(这一章|这章|本章|整章|全章|整篇)').hasMatch(text)) {
      return BibleReference(book: base.book, chapter: base.chapter);
    }
    return base;
  }

  Future<void> _send([String? preset]) async {
    if (_sending) return;
    final String text = (preset ?? _input.text).trim();
    if (text.isEmpty) return;

    await _loadAiConsent();
    if (!mounted) return;
    if (!await _ensureAiModeChosen()) return;

    _replaceBibleContextFromAnswer = false;
    _input.clear();

    // 正在等用户确认“你是这个意思吗？”：是就执行，不是就本地再问。
    if (_pendingGuess != null) {
      final _IntentGuess guess = _pendingGuess!;
      if (_isAffirmative(text)) {
        _pendingGuess = null;
        setState(() => _messages.add(_ChatMessage(text: text, mine: true)));
        await _acceptGuess(guess);
        return;
      }
      if (_isNegative(text)) {
        _pendingGuess = null;
        await _showLocalReply(
          text,
          tr(
            '那是什么意思呢？能说具体一点吗？比如“打开最新通知”“下次聚会在哪”。',
            'What did you mean? Could you be more specific? For example “open the latest notice” or “where is the next meeting”.',
          ),
        );
        return;
      }
      // 用户直接说了别的话，就按新说法重新理解。
      _pendingGuess = null;
    }

    // 正在等用户选“第一个/第二个”时，先处理选择。
    if (_pendingOpenCandidates.isNotEmpty) {
      if (_isLastChoice(text)) {
        _openCandidate(_pendingOpenCandidates.last);
        return;
      }
      if (RegExp(r'(都要|全都|都打开|两个都|都看|每个都)').hasMatch(text)) {
        await _showLocalReply(
          text,
          _candidatePrompt(
            _pendingOpenCandidates,
            intro: tr(
              '一次只能打开一个页面，你想先看哪一个？',
              'One page at a time. Which one first?',
            ),
          ),
        );
        return;
      }
      final int? choice = _choiceIndex(text);
      if (choice != null &&
          choice >= 0 &&
          choice < _pendingOpenCandidates.length) {
        _openCandidate(_pendingOpenCandidates[choice]);
        return;
      }
      final String? topic = _dataTopicTarget(text);
      if (topic != null) {
        final List<_OpenCandidate> matches = _pendingOpenCandidates
            .where((candidate) => candidate.target == topic)
            .toList(growable: false);
        if (matches.isNotEmpty) {
          _openCandidate(matches.first);
          return;
        }
      }
      if (_cancellationPattern.hasMatch(text)) {
        _pendingOpenCandidates = <_OpenCandidate>[];
        await _showLocalReply(
          text,
          tr('好，不打开了。', 'Okay, not opening it.'),
        );
        return;
      }
      _pendingOpenCandidates = <_OpenCandidate>[];
    }

    // 去掉“先打开公告，算了”里的前一句；最后一句才算数。
    final String command = _withoutCancelledClauses(text).trim();
    if (_cancellationPattern.hasMatch(text) &&
        (command.isEmpty || _fillerOnlyPattern.hasMatch(command))) {
      await _showLocalReply(
        text,
        tr('好，不打开了。', 'Okay, not opening it.'),
      );
      return;
    }

    // 问“这句经文在哪一章”时，先查本地全文；找到就回出处，
    // 不再把整句话当成站内搜索关键词。
    final String? quoteAnswer = await _scriptureQuoteAnswer(command);
    if (quoteAnswer != null) {
      if (!mounted) return;
      _replaceBibleContextFromAnswer = true;
      await _showLocalReply(text, quoteAnswer);
      return;
    }

    // 解经/圣经常识问题要直接去注释库或模型，不能被“打开圣经页”截走。
    final String? nonBible = _nonBibleNamedText(command);
    if (nonBible != null && _hasOpenVerb(command)) {
      await _showLocalReply(
        text,
        tr(
          '《$nonBible》不是圣经的一章一节，而是教会信经/信仰文件；App 里暂时没有单独页面。你可以问我“$nonBible是什么”，我来解释。',
          '“$nonBible” is not a Bible chapter or verse; it is a church creed/confession. There is no separate page in the app yet. Ask “What is $nonBible?” and I will explain.',
        ),
      );
      return;
    }
    if (!_shouldSkipLocalIntents(command)) {
      final bool handled = await _handleContextOpen(command, text);
      if (handled) return;
      if (!mounted) return;

      final _LocalNavigation? navigation = _localNavigation(command);
      if (navigation != null) {
        if (navigation.target != null) {
          Navigator.of(context).pop(navigation.target);
          return;
        }
        await _showLocalReply(
          text,
          tr(
            '要打开哪个页面？首页、内容、小组、圣经、课堂、搜索、公告、通知、设置都可以。',
            'Which page? Home, Content, Group, Bible, Class, Search, Announcements, Notifications, or Settings.',
          ),
        );
        return;
      }

      // 模糊但大概能猜到时：本地先确认，不请求模型。
      final _IntentGuess? guess = _guessIntent(command);
      if (guess != null) {
        _pendingGuess = guess;
        await _showLocalReply(text, _guessPrompt(guess));
        return;
      }
    }

    final List<String> queryTargets = _dataTopicTargets(command);
    if (queryTargets.isNotEmpty) {
      if (!_recentDataQueries.contains(command)) {
        _recentDataQueries.add(command);
        if (_recentDataQueries.length > 2) {
          _recentDataQueries.removeAt(0);
        }
      }
    } else if (!_isBareOpenCommand(command) && !_wantsDetail(command)) {
      _recentDataQueries = <String>[];
    }
    _lastDataQuery = queryTargets.isEmpty ? '' : command;
    // 已经判定为解经/圣经常识的，不要再被短句寒暄或小组模板截住。
    final String? localReply = _shouldSkipLocalIntents(command)
        ? null
        : _localAiReply(command);
    if (localReply != null) {
      await _showLocalReply(text, localReply);
      return;
    }
    BibleReference? bibleRef = _bibleRefFor(command);
    // 问的是“主祷文/使徒信经”等另一个主题时，不能把读经页当前选中的经节
    // 硬塞给后端，否则会把以弗所书6节的注释当成主祷文的答案。
    if (_isBibleKnowledgeQuestion(command) &&
        (BibleReference.parseNamed(command) != null ||
            _nonBibleNamedText(command) != null)) {
      bibleRef = BibleReference.parse(command);
    }
    if (bibleRef != null) _bibleRef = bibleRef;
    _replaceBibleContextFromAnswer =
        _isBibleKnowledgeQuestion(command) &&
        !_isBibleCommentaryQuestion(command);

    _startAiRequest(
      displayText: text,
      command: command,
      bibleRef: bibleRef,
      addUserMessage: true,
    );
  }

  Future<void> _loadAiConsent() async {
    if (_aiConsentLoaded) return;
    _aiConsented = await AiConsent.has();
    _aiConsentLoaded = true;
  }

  Future<bool> _askAiConsent() async {
    final AiConsentChoice choice = await showAiConsentDialog(context);
    if (!mounted || choice != AiConsentChoice.allow) return false;
    await AiConsent.grant();
    _aiConsented = true;
    _aiConsentLoaded = true;
    return true;
  }

  /// 第一次发送时先让用户选择工作方式，避免审核员问一个本地问题
  /// 就完全看不到同意机制。选“不启用”后仍可继续用本地/后端回答。
  Future<bool> _ensureAiModeChosen() async {
    if (_aiModeChosen) return true;
    if (_aiConsented) {
      await AiConsent.markIntroSeen();
      _aiModeChosen = true;
      return true;
    }
    if (await AiConsent.introSeen()) {
      _aiModeChosen = true;
      return true;
    }
    if (!mounted) return false;

    final AiConsentChoice choice = await showAiConsentDialog(
      context,
      firstUse: true,
    );
    if (!mounted || choice == AiConsentChoice.cancel) return false;
    await AiConsent.markIntroSeen();
    _aiModeChosen = true;
    if (choice == AiConsentChoice.allow) {
      await AiConsent.grant();
      _aiConsented = true;
      _aiConsentLoaded = true;
    } else {
      _aiConsented = false;
    }
    return true;
  }

  /// 最近三轮对话，让「那地点呢？」这种追问接得上。
  /// 这次的问题单独放在 message 里，所以去掉最后一条用户消息，不重复带。
  List<Map<String, String>> _aiHistory() {
    final List<Map<String, String>> turns = <Map<String, String>>[];
    for (final _ChatMessage item in _messages) {
      final String text = item.text.trim();
      if (text.isEmpty) continue;
      turns.add(<String, String>{
        'role': item.mine ? 'user' : 'assistant',
        'content': text.length > 400 ? text.substring(0, 400) : text,
      });
    }
    if (turns.isNotEmpty && turns.last['role'] == 'user') {
      turns.removeLast();
    }
    if (turns.length > 6) return turns.sublist(turns.length - 6);
    return turns;
  }

  void _startAiRequest({
    required String displayText,
    required String command,
    required BibleReference? bibleRef,
    required bool addUserMessage,
  }) {
    final int run = ++_localRun;
    unawaited(XiaoqingVoice.instance.stop());
    setState(() {
      _error = null;
      _sending = true;
      if (addUserMessage) {
        _messages.add(_ChatMessage(text: displayText, mine: true));
      }
      _messages.add(_ChatMessage(text: '', mine: false));
    });
    _scrollToEnd();

    final List<Map<String, String>> history = _aiHistory();
    _subscription?.cancel();
    _subscription = Api.aiChatStream(
      message: command,
      surface: widget.surface,
      bibleRef: bibleRef,
      aiConsent: _aiConsented,
      history: history,
    ).listen(
      (String delta) {
        // 停止后立刻发新问题时，旧的流可能还会吐数据，不能串到新气泡里
        if (!mounted || run != _localRun) return;
        setState(() => _messages.last.text += delta);
        XiaoqingVoice.instance.feed(delta);
        _scrollToEnd();
      },
      onError: (Object error) {
        if (run != _localRun) return;
        unawaited(
          _onAiStreamError(
            error,
            displayText: displayText,
            command: command,
            bibleRef: bibleRef,
            run: run,
          ),
        );
      },
      onDone: () {
        if (!mounted || run != _localRun) return;
        XiaoqingVoice.instance.finish();
        if (_messages.isNotEmpty && _messages.last.text.trim().isEmpty) {
          _messages.last.text = tr(
            '小青没有返回内容，请再试一次。',
            'Xiaqing returned nothing. Please try again.',
          );
        }
        if (_messages.isNotEmpty) {
          _rememberAnswerBibleRef(_messages.last.text);
        }
        setState(() => _sending = false);
        _scrollToEnd();
      },
      cancelOnError: true,
    );
  }

  Future<void> _onAiStreamError(
    Object error, {
    required String displayText,
    required String command,
    required BibleReference? bibleRef,
    required int run,
  }) async {
    if (!mounted || run != _localRun) return;
    unawaited(XiaoqingVoice.instance.stop());
    if (error is ApiException && error.code == 'ai_consent_required') {
      setState(() {
        _sending = false;
        _error = null;
        if (_messages.isNotEmpty && _messages.last.text.trim().isEmpty) {
          _messages.removeLast();
        }
      });
      final bool agreed = await _askAiConsent();
      if (!mounted) return;
      if (agreed) {
        _startAiRequest(
          displayText: displayText,
          command: command,
          bibleRef: bibleRef,
          addUserMessage: false,
        );
      } else {
        setState(() {
          _error = tr(
            '这次没有发给第三方 AI。你仍然可以问小组资料、聚会和公告。',
            'Nothing was sent to the third-party AI this time. You can still ask about group information, meetings, and announcements.',
          );
        });
      }
      return;
    }
    final String message = error is ApiException
        ? error.message
        : tr('小青暂时连不上，请稍后再试');
    setState(() {
      _sending = false;
      _error = message;
      if (_messages.isNotEmpty && _messages.last.text.trim().isEmpty) {
        _messages.removeLast();
      }
    });
  }

  void _stop() {
    _localRun += 1;
    _subscription?.cancel();
    _subscription = null;
    unawaited(XiaoqingVoice.instance.stop());
    if (!mounted) return;
    setState(() {
      _sending = false;
      if (_messages.isNotEmpty && _messages.last.text.trim().isEmpty) {
        _messages.removeLast();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final double availableHeight =
        MediaQuery.sizeOf(context).height - MediaQuery.viewInsetsOf(context).bottom;
    final double height = availableHeight * 0.84;
    final bool en = AppLanguageController.instance.isEnglish;

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Container(
        height: height,
        decoration: BoxDecoration(
          color: colors.background,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          children: <Widget>[
            const SizedBox(height: 9),
            Container(
              width: 42,
              height: 4,
              decoration: BoxDecoration(
                color: colors.hairline,
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 13, 10, 10),
              child: Row(
                children: <Widget>[
                  XiaoqingMascot(size: 44, mood: _headerMood),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          tr('小青', 'QJW Assistant'),
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          tr(
                            '$_surfaceLabel · 小组资料助手',
                            '$_surfaceLabel · group assistant',
                          ),
                          style: TextStyle(
                            color: colors.textSecondary,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  ListenableBuilder(
                    listenable: XiaoqingVoice.instance,
                    builder: (BuildContext context, Widget? _) {
                      final bool on = XiaoqingVoice.instance.enabled;
                      return IconButton(
                        onPressed: _toggleVoice,
                        style: IconButton.styleFrom(
                          backgroundColor: on
                              ? colors.accent.withValues(alpha: 0.14)
                              : null,
                        ),
                        tooltip: on
                            ? tr('关闭朗读', 'Turn off read-aloud')
                            : tr(
                                '朗读回答（微软在线语音）',
                                'Read answers aloud (Microsoft online voice)',
                              ),
                        icon: Icon(
                          on
                              ? Icons.volume_up_rounded
                              : Icons.volume_off_rounded,
                          color: on ? colors.accent : colors.textSecondary,
                        ),
                      );
                    },
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).maybePop(),
                    tooltip: tr('关闭'),
                    icon: Icon(Icons.close, color: colors.textSecondary),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: colors.divider),
            Expanded(
              child: ListView.builder(
                controller: _scroll,
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                itemCount: _messages.length,
                itemBuilder: (BuildContext context, int index) {
                  final _ChatMessage message = _messages[index];
                  final bool isLast = index == _messages.length - 1;
                  final bool thinking = _sending &&
                      isLast &&
                      message.text.trim().isEmpty;
                  final bool showGuessActions =
                      !_sending &&
                      _pendingGuess != null &&
                      isLast &&
                      !message.mine;
                  return _MessageBubble(
                    message: message,
                    showThinking: thinking,
                    onReport: !message.mine && message.text.trim().isNotEmpty
                        ? () => _reportAnswer(index)
                        : null,
                    mood: thinking
                        ? XiaoqingMood.thinking
                        : _sending && isLast
                        ? XiaoqingMood.replying
                        : XiaoqingMood.idle,
                    animate: isLast,
                    footer: showGuessActions
                        ? Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            children: <Widget>[
                              ActionChip(
                                label: Text(tr('是', 'Yes')),
                                onPressed: () => _send(tr('是', 'Yes')),
                                side: BorderSide(color: colors.accent),
                                backgroundColor: colors.accent.withValues(
                                  alpha: 0.12,
                                ),
                                visualDensity: VisualDensity.compact,
                              ),
                              ActionChip(
                                label: Text(tr('不是', 'No')),
                                onPressed: () => _send(tr('不是', 'No')),
                                side: BorderSide(color: colors.divider),
                                backgroundColor: colors.surfaceHigh,
                                visualDensity: VisualDensity.compact,
                              ),
                            ],
                          )
                        : null,
                  );
                },
              ),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                child: Row(
                  children: <Widget>[
                    Icon(Icons.info_outline, size: 15, color: colors.danger),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        _error!,
                        style: TextStyle(color: colors.danger, fontSize: 12),
                      ),
                    ),
                  ],
                ),
              ),
            if (!_sending && _pendingGuess == null)
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
                child: Row(
                  children: _quickPrompts
                      .map(
                        (String prompt) => Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ActionChip(
                            label: Text(prompt, style: const TextStyle(fontSize: 12)),
                            onPressed: () => _send(prompt),
                            side: BorderSide(color: colors.divider),
                            backgroundColor: colors.surface,
                          ),
                        ),
                      )
                      .toList(growable: false),
                ),
              ),
            if (_bibleRef != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 2, 16, 2),
                child: Row(
                  children: <Widget>[
                    Icon(
                      Icons.auto_stories_rounded,
                      size: 14,
                      color: colors.accent,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        tr(
                          '正在问：${_bibleRef!.label(false)}',
                          'Asking about ${_bibleRef!.label(true)}',
                        ),
                        style: TextStyle(
                          fontSize: 12,
                          color: colors.accent,
                        ),
                      ),
                    ),
                    InkWell(
                      onTap: () => setState(() => _bibleRef = null),
                      borderRadius: BorderRadius.circular(12),
                      child: Padding(
                        padding: const EdgeInsets.all(3),
                        child: Icon(
                          Icons.close,
                          size: 14,
                          color: colors.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 2, 12, 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: <Widget>[
                  Expanded(
                    child: TextField(
                      controller: _input,
                      minLines: 1,
                      maxLines: 4,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _send(),
                      style: TextStyle(color: colors.textPrimary, fontSize: 14),
                      decoration: InputDecoration(
                        hintText: tr('问小青…', 'Ask Xiaqing…'),
                        hintStyle: TextStyle(
                          color: colors.textSecondary,
                          fontSize: 14,
                        ),
                        filled: true,
                        fillColor: colors.surface,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 11,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(22),
                          borderSide: BorderSide(color: colors.divider),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(22),
                          borderSide: BorderSide(color: colors.divider),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(22),
                          borderSide: BorderSide(color: colors.accent),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    onPressed: _sending ? _stop : () => _send(),
                    tooltip: _sending ? tr('停止') : tr('发送'),
                    style: IconButton.styleFrom(
                      backgroundColor: _sending
                          ? colors.surfaceHigh
                          : colors.accent,
                      foregroundColor: _sending
                          ? colors.textPrimary
                          : colors.onAccent,
                    ),
                    icon: Icon(
                      _sending ? Icons.stop_rounded : Icons.arrow_upward,
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 10),
              child: Text(
                en
                    ? 'Xiaoqing can make mistakes. The group’s published information wins.'
                    : '小青可能会出错，请以小组发布的内容为准。',
                textAlign: TextAlign.center,
                style: TextStyle(color: colors.textSecondary, fontSize: 11),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 举报一条小青回答；和聊天记录一起只发被举报的那一轮。
  Future<void> _reportAnswer(int index) async {
    final _ChatMessage message = _messages[index];
    final String reply = message.text;
    String question = '';
    for (int i = index - 1; i >= 0; i -= 1) {
      if (_messages[i].mine && _messages[i].text.trim().isNotEmpty) {
        question = _messages[i].text.trim();
        break;
      }
    }
    final String? reason = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (BuildContext sheetContext) {
        final List<String> reasons = <String>[
          tr('内容不当', 'Offensive'),
          tr('骚扰或攻击', 'Harassment'),
          tr('危险建议', 'Dangerous advice'),
          tr('其他', 'Other'),
        ];
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 0, 22, 6),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    tr('举报这条回答', 'Report this answer'),
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
              for (final String reason in reasons)
                ListTile(
                  title: Text(reason),
                  trailing: Icon(
                    Icons.chevron_right,
                    size: 18,
                    color: sheetContext.colors.textSecondary,
                  ),
                  onTap: () => Navigator.of(sheetContext).pop(reason),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 6, 22, 16),
                child: Text(
                  tr(
                    '我们会尽快处理，通常在 24 小时内。',
                    'We review reports within 24 hours.',
                  ),
                  style: TextStyle(
                    fontSize: 11.5,
                    color: sheetContext.colors.textSecondary,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
    if (reason == null || !mounted) return;
    try {
      await Api.reportAi(
        question: question,
        reply: reply,
        reason: reason,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr('已收到举报，我们会尽快处理', 'Report received; we will review it soon.'),
          ),
        ),
      );
    } on ApiException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(apiErrorMessage(error))));
    }
  }
}

class _MessageBubble extends StatelessWidget {
  const _MessageBubble({
    required this.message,
    required this.showThinking,
    required this.mood,
    required this.animate,
    this.footer,
    this.onReport,
  });

  final _ChatMessage message;
  final bool showThinking;
  final XiaoqingMood mood;
  final bool animate;

  /// 跟在气泡正文后面的交互（例如“是/不是”确认）。
  final Widget? footer;

  /// 举报这条 AI 回答；用户自己发的气泡没有。
  final VoidCallback? onReport;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    if (message.mine) {
      return Align(
        alignment: Alignment.centerRight,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 300),
          margin: const EdgeInsets.only(left: 44, bottom: 10),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: colors.accent,
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(16),
              topRight: Radius.circular(16),
              bottomLeft: Radius.circular(16),
              bottomRight: Radius.circular(5),
            ),
          ),
          child: Text(
            message.text,
            style: TextStyle(
              color: colors.onAccent,
              fontSize: 14,
              height: 1.45,
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(right: 26, bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: XiaoqingMascot(
              size: 36,
              mood: mood,
              animate: animate,
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(5),
                  topRight: Radius.circular(16),
                  bottomLeft: Radius.circular(16),
                  bottomRight: Radius.circular(16),
                ),
                border: Border.all(color: colors.divider),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  if (showThinking)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        SizedBox(
                          width: 12,
                          height: 12,
                          child: CircularProgressIndicator(
                            strokeWidth: 1.7,
                            color: colors.accent,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          tr('小青正在想…', 'Thinking…'),
                          style: TextStyle(
                            color: colors.textSecondary,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    )
                  else
                    Text(
                      message.text,
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 14,
                        height: 1.5,
                      ),
                    ),
                  if (footer != null) ...<Widget>[
                    const SizedBox(height: 10),
                    footer!,
                  ],
                  if (onReport != null) ...<Widget>[
                    const SizedBox(height: 4),
                    Align(
                      alignment: Alignment.centerRight,
                      child: InkWell(
                        onTap: onReport,
                        borderRadius: BorderRadius.circular(6),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 2,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              Icon(
                                Icons.flag_outlined,
                                size: 13,
                                color: colors.textSecondary,
                              ),
                              const SizedBox(width: 3),
                              Text(
                                tr('举报', 'Report'),
                                style: TextStyle(
                                  fontSize: 11,
                                  color: colors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
