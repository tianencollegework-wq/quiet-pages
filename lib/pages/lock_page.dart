import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/app_language.dart';
import '../data/app_lock.dart';
import '../theme/app_theme.dart';

/// 打开 App 或从后台回来时要求的本机密码。
class AppLockScreen extends StatefulWidget {
  const AppLockScreen({
    super.key,
    required this.onUnlocked,
    required this.onForgot,
  });

  final VoidCallback onUnlocked;
  final Future<void> Function() onForgot;

  @override
  State<AppLockScreen> createState() => _AppLockScreenState();
}

class _AppLockScreenState extends State<AppLockScreen> {
  final TextEditingController _pin = TextEditingController();
  final FocusNode _focus = FocusNode();
  String? _error;
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _focus.requestFocus());
  }

  @override
  void dispose() {
    _pin.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _unlock() async {
    if (_checking) return;
    final String value = _pin.text.trim();
    if (value.length < 4) {
      setState(() => _error = tr('输入完整的密码'));
      return;
    }
    setState(() {
      _checking = true;
      _error = null;
    });
    final bool ok = await AppLock.verify(value);
    if (!mounted) return;
    if (ok) {
      FocusManager.instance.primaryFocus?.unfocus();
      widget.onUnlocked();
      return;
    }
    setState(() {
      _checking = false;
      _pin.clear();
      _error = tr('密码不对，再试一次');
    });
    _focus.requestFocus();
  }

  Future<void> _forgot() async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(tr('清除本机数据？')),
        content: Text(
          tr('会退出小组，并清掉这台手机上的全部内容。之后需要管理员重新发邀请才能加入。'),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(tr('取消')),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(dialogContext).colorScheme.error,
            ),
            child: Text(tr('清除')),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await widget.onForgot();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(28, 24, 28, 32),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(22),
                    child: Image.asset(
                      'assets/logo.webp',
                      width: 86,
                      height: 86,
                      fit: BoxFit.cover,
                    ),
                  ),
                  const SizedBox(height: 24),
                  Text(
                    tr('青椒味已锁定', 'QJW is locked'),
                    style: const TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.3,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    tr('输入你设置的数字密码'),
                    style: TextStyle(
                      fontSize: 14,
                      color: context.colors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 26),
                  TextField(
                    controller: _pin,
                    focusNode: _focus,
                    autofocus: true,
                    obscureText: true,
                    keyboardType: TextInputType.number,
                    textInputAction: TextInputAction.done,
                    inputFormatters: <TextInputFormatter>[
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(8),
                    ],
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 24,
                      letterSpacing: 12,
                      fontWeight: FontWeight.w600,
                    ),
                    decoration: InputDecoration(
                      hintText: '••••',
                      hintStyle: TextStyle(
                        color: context.colors.textSecondary,
                        letterSpacing: 8,
                      ),
                      errorText: _error,
                      counterText: '',
                    ),
                    onSubmitted: (_) => _unlock(),
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: _checking ? null : _unlock,
                      child: Text(_checking ? tr('核对中…') : tr('解锁')),
                    ),
                  ),
                  const SizedBox(height: 18),
                  TextButton(
                    onPressed: _checking ? null : _forgot,
                    child: Text(
                      tr('忘记密码？清除本机数据'),
                      style: TextStyle(color: context.colors.textSecondary),
                    ),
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
