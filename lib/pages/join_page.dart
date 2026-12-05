import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../data/api_error.dart';
import '../data/app_language.dart';
import '../data/session.dart';
import '../theme/app_theme.dart';
import '../widgets/app_widgets.dart';
import 'scan_invite_page.dart';

/// 没有连接时的首页：只能扫管理员生成的小组二维码加入。
class JoinPage extends StatefulWidget {
  const JoinPage({super.key, required this.onJoined});

  final Future<void> Function() onJoined;

  @override
  State<JoinPage> createState() => _JoinPageState();
}

class _JoinPageState extends State<JoinPage> {
  String? _error;
  bool _busy = false;
  /// 苹果 1.2 要求用户在发布/使用社区内容前明确接受条款。
  bool _agreed = false;

  String _legalUrl(String path) {
    final String prefix = AppLanguageController.instance.isEnglish ? '/en' : '';
    return 'https://qingjiaowei.gracelink.cc$prefix/$path';
  }

  Future<void> _connect(String raw) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await AppSession.connect(raw);
      if (!mounted) return;
      await widget.onJoined();
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = apiErrorMessage(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _scan() async {
    if (_busy || !_agreed) return;
    final String? raw = await Navigator.of(context).push<String>(
      MaterialPageRoute<String>(builder: (_) => const ScanInvitePage()),
    );
    if (raw == null || raw.isEmpty || !mounted) return;
    await _connect(raw);
  }

  /// 相机不方便或审核员只有邀请内容时，可以直接粘贴。
  /// 内容和扫码一样由 InviteTarget 校验，不是隐藏入口。
  Future<void> _pasteInvite() async {
    if (_busy || !_agreed) return;
    final String? raw = await showDialog<String>(
      context: context,
      builder: (BuildContext dialogContext) => const _PasteInviteDialog(),
    );
    if (raw == null || raw.isEmpty || !mounted) return;
    await _connect(raw);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(26, 30, 26, 34),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 430),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Center(
                    child: Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(26),
                        boxShadow: const <BoxShadow>[
                          BoxShadow(
                            color: Color(0x338BD450),
                            blurRadius: 38,
                            spreadRadius: 2,
                          ),
                        ],
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(26),
                        child: Image.asset(
                          'assets/logo.webp',
                          width: 108,
                          height: 108,
                          fit: BoxFit.cover,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 30),
                  Text(
                    tr('连接你的小组', 'Connect to your group'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 27,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.4,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    tr('这个 App 只显示你们小组的内容。第一次使用，扫管理员生成的小组二维码，或粘贴管理员发来的邀请加入。'),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 14,
                      height: 1.75,
                      color: context.colors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 18),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Checkbox(
                        value: _agreed,
                        onChanged: _busy
                            ? null
                            : (bool? value) =>
                                  setState(() => _agreed = value ?? false),
                      ),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: Text(
                            tr(
                              '我已阅读并同意下面的服务条款和隐私政策，也了解小组内容会保存在这台手机上。',
                              'I have read and agree to the Terms of Service and Privacy Policy below, and understand group content is saved on this phone.',
                            ),
                            style: TextStyle(
                              fontSize: 12.5,
                              height: 1.55,
                              color: context.colors.textSecondary,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  FilledButton.icon(
                    onPressed: _busy || !_agreed ? null : _scan,
                    icon: _busy
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.qr_code_scanner),
                    label: Text(_busy ? tr('正在加入…') : tr('扫小组二维码')),
                  ),
                  const SizedBox(height: 4),
                  TextButton.icon(
                    onPressed: _busy || !_agreed ? null : _pasteInvite,
                    icon: const Icon(Icons.content_paste, size: 18),
                    label: Text(tr('粘贴邀请', 'Paste invite')),
                  ),
                  if (_error != null) ...<Widget>[
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: context.colors.danger.withValues(alpha: 0.10),
                        borderRadius: BorderRadius.circular(11),
                        border: Border.all(
                          color: context.colors.danger.withValues(alpha: 0.35),
                        ),
                      ),
                      child: Text(
                        _error!,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12.5,
                          height: 1.5,
                          color: context.colors.danger,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 24),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: context.colors.surface,
                      borderRadius: AppRadius.cover,
                      border: Border.all(color: context.colors.divider),
                    ),
                    child: Column(
                      children: <Widget>[
                        _JoinHint(
                          icon: Icons.qr_code_2,
                          text: tr('二维码 24 小时内有效，能加几台手机由管理员设置。'),
                        ),
                        const SizedBox(height: 10),
                        _JoinHint(
                          icon: Icons.photo_library_outlined,
                          text: tr('相机不方便时，可以在扫码页从相册选二维码图片，或直接粘贴邀请。'),
                        ),
                        const SizedBox(height: 10),
                        _JoinHint(
                          icon: Icons.lock_outline,
                          text: tr('二维码只能在青椒味 App 里使用，不是可以转发的链接。'),
                        ),
                      ],
                    ),
                  ),
                  if (kIsWeb) ...<Widget>[
                    const SizedBox(height: 14),
                    Text(
                      tr('电脑上如果摄像头不方便，请用手机 App 扫码或粘贴邀请加入。'),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.6,
                        color: context.colors.textSecondary,
                      ),
                    ),
                  ],
                  const SizedBox(height: 18),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      TextButton(
                        onPressed: () {
                          openExternal(context, _legalUrl('privacy'));
                        },
                        child: Text(tr('隐私政策', 'Privacy Policy')),
                      ),
                      Text(
                        tr('·', '·'),
                        style: TextStyle(color: context.colors.textSecondary),
                      ),
                      TextButton(
                        onPressed: () {
                          openExternal(context, _legalUrl('terms'));
                        },
                        child: Text(tr('服务条款', 'Terms of Service')),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _JoinHint extends StatelessWidget {
  const _JoinHint({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Icon(icon, size: 17, color: context.colors.accent),
        const SizedBox(width: 9),
        Expanded(
          child: Text(
            text,
            style: TextStyle(
              fontSize: 12,
              height: 1.6,
              color: context.colors.textSecondary,
            ),
          ),
        ),
      ],
    );
  }
}

/// 粘贴邀请的输入框。对话框自己管 controller，退场动画走完才释放。
class _PasteInviteDialog extends StatefulWidget {
  const _PasteInviteDialog();

  @override
  State<_PasteInviteDialog> createState() => _PasteInviteDialogState();
}

class _PasteInviteDialogState extends State<_PasteInviteDialog> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(tr('粘贴邀请', 'Paste invite')),
      content: TextField(
        controller: _controller,
        autofocus: true,
        minLines: 2,
        maxLines: 4,
        autocorrect: false,
        enableSuggestions: false,
        keyboardType: TextInputType.url,
        decoration: InputDecoration(
          hintText: tr(
            '粘贴管理员发来的邀请内容',
            'Paste the invite from your group admin',
          ),
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(tr('取消', 'Cancel')),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_controller.text.trim()),
          child: Text(tr('连接', 'Connect')),
        ),
      ],
    );
  }
}
