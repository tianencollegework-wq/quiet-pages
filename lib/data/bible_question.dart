/// 判断一句话是不是在问“这节经文在哪一章/哪一卷”。
///
/// 只有同时出现“问出处”和圣经相关词才算；普通站内搜索
/// （例如“搜索 恩典”）不能被误判。
bool isScriptureLocationQuestion(String text) {
  final bool asksLocation = RegExp(
    r'(几章几节|第几章|第几节|哪一章|哪一节|哪章|哪节|哪卷|出处|在哪|哪里|什么地方)',
  ).hasMatch(text);
  if (!asksLocation) return false;
  return RegExp(
    r'(圣经|经文|耶和华|耶稣|基督|圣灵|福音|书|章|节|主)',
  ).hasMatch(text);
}

/// 从“你给我搜一下那啥很经典的，你要专心仰赖耶和华那是几章几节来着”
/// 里提取“你要专心仰赖耶和华”。
///
/// 返回 null 表示没有足够像引文的内容，交给原来的搜索/模型流程。
String? scriptureQuoteFromQuestion(String text) {
  if (!isScriptureLocationQuestion(text)) return null;

  final RegExpMatch? location = RegExp(
    r'(几章几节|第几章|第几节|哪一卷|哪一章|哪一节|哪章|哪节|在哪儿?|在哪里?|什么地方|出处)',
  ).firstMatch(text);
  if (location == null) return null;

  String quote = text.substring(0, location.start).trim();
  final int lastBreak = quote.lastIndexOf(RegExp(r'[，,。；;！!？?]'));
  if (lastBreak >= 0) quote = quote.substring(lastBreak + 1);
  quote = quote.trim();

  // 去掉句尾的“那是 / 这是 / 在 / 来着”等问句成分。
  quote = quote
      .replaceFirst(
        RegExp(r'(?:那|这)?(?:是|在)?(?:大概|可能|应该)?(?:来着)?[。.!！?？\s]*$'),
        '',
      )
      .trim();

  // 去掉“搜一下、那啥、很经典的、圣经里说”等口语前缀。
  final List<RegExp> prefixes = <RegExp>[
    RegExp(r'^(?:帮我|给我|麻烦你?|你)?(?:搜一下|搜一搜|搜搜|搜索|查一下|查查|查找|找一下|找找)(?:一下)?[：:，,\s]*'),
    RegExp(r'^(?:那啥|那什么|那个|很经典的|经典的|一句|一句话|一句经文|经文|圣经里说|圣经说)[：:，,\s]*'),
  ];
  for (final RegExp prefix in prefixes) {
    quote = quote.replaceFirst(prefix, '').trim();
  }

  if (quote.length < 4 || quote.length > 80) return null;
  if (RegExp(r'^(?:耶和华|耶稣|基督|神|主|圣经|经文|这节|那句|哪节)$').hasMatch(quote)) {
    return null;
  }
  return quote;
}
