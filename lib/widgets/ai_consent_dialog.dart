import 'package:flutter/material.dart';

import '../data/app_language.dart';
import 'app_widgets.dart';

/// 第一次发送消息时让用户选择小青的工作方式；
/// 后端确认某次回答需要第三方模型时也会再次调用。
enum AiConsentChoice { allow, localOnly, cancel }

Future<AiConsentChoice> showAiConsentDialog(
  BuildContext context, {
  bool firstUse = false,
}) async {
  final String privacyUrl =
      'https://qingjiaowei.gracelink.cc'
      '${AppLanguageController.instance.isEnglish ? '/en' : ''}/privacy';

  final AiConsentChoice? choice = await showDialog<AiConsentChoice>(
    context: context,
    barrierDismissible: false,
    builder: (BuildContext dialogContext) {
      return AlertDialog(
        title: Text(
          firstUse
              ? tr('小青的工作方式', 'How Xiaqing works')
              : tr('使用第三方 AI 前', 'Before using third-party AI'),
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              if (firstUse) ...<Widget>[
                Text(
                  tr(
                    '你可以先选择小青是否使用第三方 AI；之后可以在设置里更改。',
                    'Choose whether Xiaqing may use third-party AI. You can change this later in Settings.',
                  ),
                ),
                const SizedBox(height: 12),
              ],
              Text(
                tr(
                  '小青会先在手机本地和青椒味服务器（Cloudflare）查小组资料、处理常见问题。这些步骤不会把问题发给第三方模型，也不占用模型次数。',
                  'Xiaqing first handles group lookups and common questions on your device and on the QJW server (Cloudflare). Those steps do not send your question to a third-party model or use the model quota.',
                ),
              ),
              const SizedBox(height: 12),
              Text(
                tr(
                  '只有本地和服务器都回答不了、需要生成回答时，才会把问题内容、界面语言、所在页面、经文位置和小组公开资料发给第三方模型。默认服务商是 Z.ai 的 GLM；主服务不可用时可能切换到 DeepSeek。',
                  'Only when neither your device nor the group server can answer does QJW send your question, interface language, current page, Bible reference, and the group’s public material to a third-party model. The default is Z.ai’s GLM; if the primary service is unavailable, QJW may fall back to DeepSeek.',
                ),
              ),
              const SizedBox(height: 12),
              Text(
                tr(
                  '即使允许，本地和服务器能回答的问题仍然不会发给第三方模型。',
                  'Even if you allow it, questions answered locally or by the group server are still not sent to a third-party model.',
                ),
              ),
              const SizedBox(height: 12),
              Text(
                tr(
                  '青椒味不保存聊天历史；为了限制每日模型回答次数，只按设备记录次数，不保存问题原文。',
                  'QJW does not keep chat history. To enforce the daily model-answer limit, it records only a count per device, not the question text.',
                ),
              ),
              const SizedBox(height: 12),
              Text(
                tr(
                  '请不要输入身份证、银行卡、密码、健康情况等敏感信息。AI 回答可能不准确，不能代替讲员、医生、律师等专业意见。',
                  'Do not enter ID numbers, bank details, passwords, health information, or other sensitive personal information. AI answers may be inaccurate and are not a substitute for your teacher, doctor, lawyer, or other professional advice.',
                ),
              ),
            ],
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () {
              openExternal(dialogContext, privacyUrl);
            },
            child: Text(tr('隐私政策', 'Privacy Policy')),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(
              firstUse ? AiConsentChoice.localOnly : AiConsentChoice.cancel,
            ),
            child: Text(
              firstUse
                  ? tr('不启用第三方 AI', 'Do not use third-party AI')
                  : tr('取消', 'Cancel'),
            ),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(dialogContext).pop(AiConsentChoice.allow),
            child: Text(
              firstUse
                  ? tr('允许第三方 AI', 'Allow third-party AI')
                  : tr('同意并继续', 'Agree and continue'),
            ),
          ),
        ],
      );
    },
  );
  return choice ?? AiConsentChoice.cancel;
}
