import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/ai_consent.dart';
import '../data/api.dart';
import '../data/app_language.dart';
import '../data/app_lock.dart';
import '../data/session.dart';
import '../theme/app_theme.dart';
import '../widgets/ai_consent_dialog.dart';
import '../widgets/app_widgets.dart';
import 'settings_about_page.dart';
import 'settings_preferences_page.dart';

/// 设置：只保留小组、应用锁、偏好入口、关于和退出，其他选项在二级页。
class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, this.onDisconnected});

  /// App 最外层负责真正退出并清除数据，这里只负责确认和触发。
  final Future<void> Function()? onDisconnected;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  bool _loading = true;
  bool _lockEnabled = false;
  bool _lockBusy = false;
  bool _aiConsent = false;
  bool _deleting = false;

  String _legalUrl(String path) {
    final String prefix = AppLanguageController.instance.isEnglish ? '/en' : '';
    return 'https://qingjiaowei.gracelink.cc$prefix/$path';
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final bool lock = await AppLock.isEnabled();
    final bool aiConsent = await AiConsent.has();
    if (!mounted) return;
    setState(() {
      _lockEnabled = lock;
      _aiConsent = aiConsent;
      _loading = false;
    });
  }

  Future<void> _toggleAiConsent() async {
    if (_aiConsent) {
      final bool? revoke = await showDialog<bool>(
        context: context,
        builder: (BuildContext dialogContext) => AlertDialog(
          title: Text(tr('撤回 AI 同意？', 'Withdraw AI consent?')),
          content: Text(
            tr(
              '撤回后，本地和小组资料查询仍然可用；需要第三方模型生成回答时，会再次询问你。',
              'Local and group-server lookups will still work. You will be asked again when a third-party model is needed.',
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(tr('取消', 'Cancel')),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              style: TextButton.styleFrom(
                foregroundColor: Theme.of(dialogContext).colorScheme.error,
              ),
              child: Text(tr('撤回', 'Withdraw')),
            ),
          ],
        ),
      );
      if (revoke != true) return;
      await AiConsent.revoke();
      if (!mounted) return;
      setState(() => _aiConsent = false);
      return;
    }

    final AiConsentChoice choice = await showAiConsentDialog(context);
    if (!mounted || choice != AiConsentChoice.allow) return;
    await AiConsent.grant();
    if (!mounted) return;
    setState(() => _aiConsent = true);
  }

  Future<void> _confirmDisconnect() async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(tr('退出并清除所有数据？')),
        content: Text(tr('这台手机上的内容、阅读记录和应用锁都会清掉，并退出小组。\n\n之后需要管理员重新发邀请才能加入。')),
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
            child: Text(tr('退出并清除')),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    await widget.onDisconnected?.call();
    if (!mounted) return;
    Navigator.of(context).popUntil((Route<dynamic> route) => route.isFirst);
  }

  Future<void> _toggleLock(bool value) async {
    if (_lockBusy) return;
    setState(() => _lockBusy = true);
    try {
      if (value) {
        final String? pin = await _askNewPin();
        if (pin == null) return;
        await AppLock.setPin(pin);
        if (!mounted) return;
        setState(() => _lockEnabled = true);
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(tr('应用锁已打开'))));
      } else {
        final String? pin = await _askCurrentPin(tr('关闭应用锁'));
        if (pin == null) return;
        if (!await AppLock.verify(pin)) {
          if (!mounted) return;
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(tr('密码不对，应用锁没有关闭'))));
          return;
        }
        await AppLock.clear();
        if (!mounted) return;
        setState(() => _lockEnabled = false);
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(tr('应用锁已关闭'))));
      }
    } finally {
      if (mounted) setState(() => _lockBusy = false);
    }
  }

  Future<void> _changePin() async {
    if (_lockBusy) return;
    setState(() => _lockBusy = true);
    try {
      final String? current = await _askCurrentPin(tr('修改应用锁密码'));
      if (current == null) return;
      if (!await AppLock.verify(current)) {
        if (!mounted) return;
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(tr('现在的密码不对'))));
        return;
      }
      final String? next = await _askNewPin();
      if (next == null) return;
      await AppLock.setPin(next);
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(tr('密码改好了'))));
    } finally {
      if (mounted) setState(() => _lockBusy = false);
    }
  }

  Future<String?> _askCurrentPin(String title) {
    return _pinDialog(
      title: title,
      hint: tr('输入现在的密码'),
      action: tr('继续'),
      confirm: (String value) async => value.length >= 4,
    );
  }

  Future<String?> _askNewPin() {
    return _pinDialog(
      title: tr('设置应用锁'),
      hint: tr('4–8 位数字'),
      action: tr('打开应用锁'),
      confirmNew: true,
      confirm: (String value) async => true,
    );
  }

  Future<String?> _pinDialog({
    required String title,
    required String hint,
    required String action,
    required Future<bool> Function(String value) confirm,
    bool confirmNew = false,
  }) async {
    final TextEditingController first = TextEditingController();
    final TextEditingController second = TextEditingController();
    String? error;
    bool busy = false;

    final String? result = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext dialogContext) {
        return StatefulBuilder(
          builder: (BuildContext context, StateSetter setDialogState) {
            Future<void> submit() async {
              if (busy) return;
              final String value = first.text.trim();
              if (value.length < 4) {
                setDialogState(() => error = tr('至少 4 位数字'));
                return;
              }
              if (confirmNew && value != second.text.trim()) {
                setDialogState(() => error = tr('两次输入的不一样'));
                return;
              }
              setDialogState(() {
                busy = true;
                error = null;
              });
              final bool ok = await confirm(value);
              if (!dialogContext.mounted) return;
              if (!ok) {
                setDialogState(() {
                  busy = false;
                  error = tr('密码不对');
                  first.clear();
                });
                return;
              }
              Navigator.of(dialogContext).pop(value);
            }

            return AlertDialog(
              title: Text(title),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  TextField(
                    controller: first,
                    autofocus: true,
                    obscureText: true,
                    keyboardType: TextInputType.number,
                    inputFormatters: <TextInputFormatter>[
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(8),
                    ],
                    decoration: InputDecoration(
                      hintText: hint,
                      errorText: error,
                    ),
                    onSubmitted: (_) => submit(),
                  ),
                  if (confirmNew) ...<Widget>[
                    const SizedBox(height: 12),
                    TextField(
                      controller: second,
                      obscureText: true,
                      keyboardType: TextInputType.number,
                      inputFormatters: <TextInputFormatter>[
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(8),
                      ],
                      decoration: InputDecoration(hintText: tr('再输一次')),
                      onSubmitted: (_) => submit(),
                    ),
                  ],
                ],
              ),
              actions: <Widget>[
                TextButton(
                  onPressed: busy
                      ? null
                      : () => Navigator.of(dialogContext).pop(),
                  child: Text(tr('取消')),
                ),
                TextButton(
                  onPressed: busy ? null : submit,
                  child: Text(busy ? tr('请稍候…') : action),
                ),
              ],
            );
          },
        );
      },
    );
    // 等对话框退场动画走完再释放输入框，避免 used after disposed
    Future<void>.delayed(const Duration(milliseconds: 500), () {
      first.dispose();
      second.dispose();
    });
    return result;
  }

  Future<void> _requestServerDeletion() async {
    if (_deleting) return;
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(tr('永久删除服务器数据？')),
        content: Text(
          tr(
            '会立刻删掉这台手机在服务器上的报名、同行人、作业、测验和小青记录。老师那边的批改和统计也会少掉这些记录。\n\n删完会退出小组，本机内容一起清空，不能恢复。',
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(tr('取消', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
            ),
            child: Text(tr('永久删除', 'Delete permanently')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    setState(() => _deleting = true);
    try {
      await Api.deleteDeviceData();
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() => _deleting = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
      return;
    } catch (_) {
      if (!mounted) return;
      setState(() => _deleting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr(
              '删除失败，请检查网络后再试',
              'Delete failed. Check your connection and try again.',
            ),
          ),
        ),
      );
      return;
    }
    // 服务器已删除；本地内容也跟着清掉，回到加入页。
    await widget.onDisconnected?.call();
    if (!mounted) return;
    Navigator.of(context).popUntil((Route<dynamic> route) => route.isFirst);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          onPressed: () => Navigator.of(context).maybePop(),
          tooltip: tr('返回'),
          icon: const Icon(Icons.arrow_back),
        ),
        title: Text(tr('设置')),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 36),
              children: <Widget>[
                const _SectionLabel('小组与本机', 'Group & device'),
                _card(<Widget>[
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                    leading: Icon(
                      Icons.verified_user_outlined,
                      color: context.colors.accent,
                    ),
                    title: Text(AppSession.groupName ?? tr('已加入小组')),
                    subtitle: Text(
                      AppSession.deviceName == null
                          ? tr('这台手机可以看小组内容')
                          : tr(
                              '这台手机 · ${AppSession.deviceName}',
                              'This phone · ${AppSession.deviceName}',
                            ),
                    ),
                  ),
                  Divider(height: 1, color: context.colors.divider),
                  SwitchListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                    secondary: const Icon(Icons.lock_outline),
                    title: Text(tr('应用锁')),
                    subtitle: Text(tr('打开 App 或离开超过 30 秒后，要输入密码')),
                    value: _lockEnabled,
                    onChanged: _lockBusy ? null : _toggleLock,
                  ),
                  if (_lockEnabled) ...<Widget>[
                    Divider(height: 1, color: context.colors.divider),
                    ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                      ),
                      leading: Icon(
                        Icons.password,
                        color: context.colors.textSecondary,
                      ),
                      title: Text(tr('修改应用锁密码')),
                      trailing: Icon(
                        Icons.chevron_right,
                        size: 20,
                        color: context.colors.textSecondary,
                      ),
                      onTap: _lockBusy ? null : _changePin,
                    ),
                  ],
                ]),
                const SizedBox(height: 24),
                const _SectionLabel('偏好', 'Preferences'),
                _card(<Widget>[
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                    leading: Icon(
                      Icons.tune,
                      color: context.colors.accent,
                    ),
                    title: Text(tr('偏好设置', 'Preferences')),
                    subtitle: Text(
                      tr('通知、外观、语言、圣经字号和缓存清理'),
                    ),
                    trailing: Icon(
                      Icons.chevron_right,
                      size: 20,
                      color: context.colors.textSecondary,
                    ),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (BuildContext _) =>
                            const SettingsPreferencesPage(),
                      ),
                    ),
                  ),
                ]),
                const SizedBox(height: 24),
                const _SectionLabel('关于', 'About'),
                _card(<Widget>[
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                    leading: Icon(
                      Icons.info_outline,
                      color: context.colors.textSecondary,
                    ),
                    title: Text(tr('关于青椒味', 'About QJW')),
                    subtitle: Text(tr('版本、更新和圣经资料说明')),
                    trailing: Icon(
                      Icons.chevron_right,
                      size: 20,
                      color: context.colors.textSecondary,
                    ),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (BuildContext _) => const SettingsAboutPage(),
                      ),
                    ),
                  ),
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                    leading: Icon(
                      Icons.smart_toy_outlined,
                      color: context.colors.textSecondary,
                    ),
                    title: Text(
                      tr('小青与第三方 AI', 'Xiaoqing & third-party AI'),
                    ),
                    subtitle: Text(
                      _aiConsent
                          ? tr(
                              '已同意；只有本地和小组服务器回答不了时才使用模型',
                              'Allowed; used only when local and group-server answers are not enough',
                            )
                          : tr(
                              '未同意；只使用本地和小组服务器回答',
                              'Not allowed; only local and group-server answers are used',
                            ),
                    ),
                    trailing: Icon(
                      Icons.chevron_right,
                      size: 20,
                      color: context.colors.textSecondary,
                    ),
                    onTap: _toggleAiConsent,
                  ),
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                    leading: Icon(
                      Icons.support_agent_outlined,
                      color: context.colors.textSecondary,
                    ),
                    title: Text(tr('帮助与反馈', 'Help & feedback')),
                    subtitle: Text(
                      tr(
                        '遇到问题或举报内容',
                        'Get help or report content',
                      ),
                    ),
                    trailing: Icon(
                      Icons.open_in_new,
                      size: 18,
                      color: context.colors.textSecondary,
                    ),
                    onTap: () {
                      openExternal(
                        context,
                        'mailto:contact@gracelink.cc?subject=QJW%20support',
                      );
                    },
                  ),
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                    leading: Icon(
                      Icons.privacy_tip_outlined,
                      color: context.colors.textSecondary,
                    ),
                    title: Text(tr('隐私政策', 'Privacy Policy')),
                    subtitle: Text(
                      tr('青椒味如何收集和使用信息', 'How QJW handles your information'),
                    ),
                    trailing: Icon(
                      Icons.open_in_new,
                      size: 18,
                      color: context.colors.textSecondary,
                    ),
                    onTap: () {
                      openExternal(context, _legalUrl('privacy'));
                    },
                  ),
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                    leading: Icon(
                      Icons.description_outlined,
                      color: context.colors.textSecondary,
                    ),
                    title: Text(tr('服务条款', 'Terms of Service')),
                    subtitle: Text(tr('使用青椒味的规则', 'Rules for using QJW')),
                    trailing: Icon(
                      Icons.open_in_new,
                      size: 18,
                      color: context.colors.textSecondary,
                    ),
                    onTap: () {
                      openExternal(context, _legalUrl('terms'));
                    },
                  ),
                ]),
                const SizedBox(height: 32),
                const _SectionLabel('危险操作', 'Danger zone'),
                _card(<Widget>[
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                    leading: Icon(
                      Icons.delete_forever_outlined,
                      color: context.colors.textSecondary,
                    ),
                    title: Text(tr('删除服务器数据')),
                    subtitle: Text(
                      tr('报名、作业、测验、小青记录；立即删除，不能恢复'),
                    ),
                    trailing: _deleting
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Icon(
                            Icons.chevron_right,
                            size: 20,
                            color: context.colors.textSecondary,
                          ),
                    onTap: _deleting ? null : _requestServerDeletion,
                  ),
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                    leading: Icon(Icons.logout, color: context.colors.danger),
                    title: Text(
                      tr('退出并清除所有数据'),
                      style: TextStyle(color: context.colors.danger),
                    ),
                    subtitle: Text(tr('需要管理员重新邀请才能加入')),
                    trailing: Icon(
                      Icons.chevron_right,
                      size: 20,
                      color: context.colors.textSecondary,
                    ),
                    onTap: _confirmDisconnect,
                  ),
                ]),
              ],
            ),
    );
  }

  Widget _card(List<Widget> children) {
    final List<Widget> items = <Widget>[];
    for (int i = 0; i < children.length; i += 1) {
      items.add(children[i]);
      if (i != children.length - 1) {
        items.add(Divider(height: 1, color: context.colors.divider));
      }
    }
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: AppRadius.card,
      ),
      child: Column(children: items),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text, [this.en]);

  final String text;
  final String? en;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
      child: Text(
        tr(text, en),
        style: TextStyle(
          fontSize: 12,
          letterSpacing: 1.4,
          fontWeight: FontWeight.w600,
          color: context.colors.textSecondary,
        ),
      ),
    );
  }
}
