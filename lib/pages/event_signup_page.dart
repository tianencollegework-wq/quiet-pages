import 'dart:async';

import 'package:flutter/material.dart';

import '../data/api.dart';
import '../data/app_language.dart';
import '../data/models.dart';
import '../data/reminder_scheduler.dart';
import '../theme/app_theme.dart';

/// 单独一页填报名：姓名、同行人、联系方式、备注。
///
/// 从活动详情页底部的「立即报名 / 修改报名信息」进来，提交或取消后
/// `Navigator.pop` 回一个结果，由详情页决定提示和刷新：
/// - `'saved'` 报名或修改成功
/// - `'waitlist'` 名额满了，进了候补
/// - `'cancelled'` 取消了报名
class EventSignupPage extends StatefulWidget {
  const EventSignupPage({super.key, required this.detail});

  final ClassEventDetail detail;

  @override
  State<EventSignupPage> createState() => _EventSignupPageState();
}

class _EventSignupPageState extends State<EventSignupPage> {
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _contactController = TextEditingController();
  final TextEditingController _noteController = TextEditingController();
  final List<TextEditingController> _guestControllers =
      <TextEditingController>[];

  bool _busy = false;

  ClassEventDetail get _detail => widget.detail;
  bool get _editing => _detail.mySignup != null;

  @override
  void initState() {
    super.initState();
    // 改报名时把上次填的带出来；第一次报名保持空白，因为每场来的人可能不一样。
    final EventSignup? signup = _detail.mySignup;
    _nameController.text = signup?.name ?? '';
    _contactController.text = signup?.contact ?? '';
    _noteController.text = signup?.note ?? '';
    for (final String guest in signup?.guests ?? const <String>[]) {
      _guestControllers.add(TextEditingController(text: guest));
    }
  }

  @override
  void dispose() {
    for (final TextEditingController controller in _guestControllers) {
      controller.dispose();
    }
    _nameController.dispose();
    _contactController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  void _snack(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  void _addGuest() {
    if (_guestControllers.length >= 3) {
      _snack(tr('最多带 3 位同行人'));
      return;
    }
    setState(() {
      _guestControllers.add(TextEditingController());
    });
  }

  void _removeGuest(int index) {
    setState(() {
      _guestControllers.removeAt(index).dispose();
    });
  }

  Future<void> _submit() async {
    if (_busy) return;
    final String name = _nameController.text.trim();
    if (name.isEmpty) {
      _snack(tr('请先填写姓名'));
      return;
    }
    if (_detail.askContact && _contactController.text.trim().isEmpty) {
      _snack(tr('请填写联系方式'));
      return;
    }
    final List<String> guests = _guestControllers
        .map((TextEditingController controller) => controller.text.trim())
        .where((String guest) => guest.isNotEmpty)
        .toList(growable: false);
    setState(() => _busy = true);
    try {
      final String status = await Api.signupEvent(
        _detail.id,
        name: name,
        guests: guests,
        contact: _contactController.text.trim(),
        note: _noteController.text.trim(),
      );
      // 报名状态变了，马上重排活动提醒（候补转正也靠下一次同步）
      unawaited(ReminderScheduler.instance.sync());
      if (!mounted) return;
      Navigator.of(context).pop(status == 'waitlist' ? 'waitlist' : 'saved');
    } catch (error) {
      if (!mounted) return;
      setState(() => _busy = false);
      _snack(apiErrorMessage(error));
    }
  }

  Future<void> _cancelSignup() async {
    if (_busy) return;
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(tr('取消报名？')),
        content: Text(tr('取消后名额会立刻放出来，候补的人可能自动转正。确定取消吗？')),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(tr('再想想')),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(tr('取消报名')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await Api.cancelEvent(_detail.id);
      unawaited(ReminderScheduler.instance.sync());
      if (!mounted) return;
      Navigator.of(context).pop('cancelled');
    } catch (error) {
      if (!mounted) return;
      setState(() => _busy = false);
      _snack(apiErrorMessage(error));
    }
  }

  String get _submitLabel {
    if (_editing) return tr('保存修改');
    if (_detail.full) return tr('加入候补');
    return tr('提交报名', 'Submit sign-up');
  }

  @override
  Widget build(BuildContext context) {
    final bool canCancel = _editing && _detail.mySignup!.canCancel;
    return Scaffold(
      appBar: AppBar(title: Text(_editing ? tr('修改报名') : tr('报名'))),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
        children: <Widget>[
          Text(
            tr(
              '报名信息在截止前都可以回来改，提交后不用再找组织者。',
              'You can come back and edit this until sign-up closes.',
            ),
            style: TextStyle(
              fontSize: 12.5,
              height: 1.55,
              color: context.colors.textSecondary,
            ),
          ),
          const SizedBox(height: 18),
          Text(
            tr('你的姓名'),
            style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          _input(
            controller: _nameController,
            hint: tr('请填写姓名', 'Enter your name'),
            maxLength: 40,
          ),
          if (_detail.allowGuests) ...<Widget>[
            const SizedBox(height: 18),
            Text(
              tr('同行人（最多 3 位）'),
              style: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            for (int i = 0; i < _guestControllers.length; i += 1) ...<Widget>[
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: _input(
                        controller: _guestControllers[i],
                        hint: tr('同行人姓名'),
                        maxLength: 40,
                      ),
                    ),
                    IconButton(
                      onPressed: () => _removeGuest(i),
                      icon: const Icon(Icons.close, size: 19),
                      tooltip: tr('去掉这一位'),
                    ),
                  ],
                ),
              ),
            ],
            if (_guestControllers.length < 3)
              TextButton.icon(
                onPressed: _addGuest,
                icon: const Icon(Icons.add, size: 18),
                label: Text(tr('加一位同行人')),
              ),
          ],
          if (_detail.askContact) ...<Widget>[
            const SizedBox(height: 18),
            Text(
              tr('联系方式'),
              style: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            _input(
              controller: _contactController,
              hint: tr('手机号或微信，只有组织者能看到'),
              maxLength: 60,
            ),
          ],
          const SizedBox(height: 18),
          Text(
            tr('备注（可留空）'),
            style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          _input(
            controller: _noteController,
            hint: tr('例如：需要接送、会晚到', 'e.g. need a ride, arriving late'),
            maxLength: 500,
            maxLines: 3,
          ),
          if (_detail.full && !_editing) ...<Widget>[
            const SizedBox(height: 14),
            Text(
              tr(
                '名额已经满了，提交后会先放进候补。',
                'The event is full. You will join the waitlist after you submit.',
              ),
              style: TextStyle(
                fontSize: 12.5,
                height: 1.5,
                color: context.colors.warning,
              ),
            ),
          ],
        ],
      ),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: context.colors.surface,
          border: Border(
            top: BorderSide(
              color: context.colors.textSecondary.withValues(alpha: 0.14),
            ),
          ),
        ),
        child: SafeArea(
          top: false,
          minimum: const EdgeInsets.fromLTRB(20, 10, 20, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              SizedBox(
                width: double.infinity,
                height: 52,
                child: FilledButton(
                  onPressed: _busy ? null : _submit,
                  child: _busy
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(
                          _submitLabel,
                          style: const TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                ),
              ),
              if (canCancel)
                TextButton(
                  onPressed: _busy ? null : _cancelSignup,
                  style: TextButton.styleFrom(
                    foregroundColor: context.colors.danger,
                  ),
                  child: Text(tr('取消报名')),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _input({
    required TextEditingController controller,
    required String hint,
    required int maxLength,
    int maxLines = 1,
  }) {
    return TextField(
      controller: controller,
      maxLength: maxLength,
      maxLines: maxLines,
      textInputAction: maxLines > 1
          ? TextInputAction.newline
          : TextInputAction.done,
      decoration: InputDecoration(
        hintText: hint,
        counterText: '',
        filled: true,
        fillColor: context.colors.surface,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 15,
        ),
        border: OutlineInputBorder(
          borderRadius: AppRadius.cover,
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: AppRadius.cover,
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: AppRadius.cover,
          borderSide: BorderSide(color: context.colors.accent),
        ),
      ),
    );
  }
}
