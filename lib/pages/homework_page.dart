import 'dart:async';

import 'package:flutter/material.dart';

import '../data/api.dart';
import '../data/app_language.dart';
import '../data/format.dart';
import '../data/homework_draft.dart';
import '../data/models.dart';
import '../data/reminder_scheduler.dart';
import '../data/xiaoqing_float_state.dart';
import '../theme/app_theme.dart';
import '../widgets/app_widgets.dart';

/// 一份作业：一页问卷，截止前可以反复改（草稿只在手机上），
/// 提交后组织者才看得到；组织者发回修正后可以再改、重新提交。
class HomeworkPage extends StatefulWidget {
  const HomeworkPage({super.key, required this.homeworkId});

  final int homeworkId;

  @override
  State<HomeworkPage> createState() => _HomeworkPageState();
}

class _HomeworkPageState extends State<HomeworkPage>
    with WidgetsBindingObserver {
  HomeworkDetail? _detail;
  String? _error;
  bool _loading = true;
  bool _busy = false;

  final TextEditingController _nameController = TextEditingController();
  final Map<int, TextEditingController> _essayControllers =
      <int, TextEditingController>{};
  final Map<int, String> _answers = <int, String>{};
  final XiaoqingFloatSuppression _floatSuppression =
      XiaoqingFloatSuppression();
  Timer? _draftTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void dispose() {
    _floatSuppression.dispose();
    WidgetsBinding.instance.removeObserver(this);
    _draftTimer?.cancel();
    unawaited(_saveDraftNow());
    for (final TextEditingController controller in _essayControllers.values) {
      controller.dispose();
    }
    _nameController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden) {
      unawaited(_saveDraftNow());
    }
  }

  Future<void> _load() async {
    try {
      final HomeworkDetail detail = await Api.homework(widget.homeworkId);
      HomeworkDraft? draft;
      final int submissionId = detail.mySubmission?.id ?? 0;
      if (detail.mySubmission == null || detail.isReturned) {
        draft = await HomeworkDraftStore.read(detail.id);
        if (draft != null && draft.submissionId != submissionId) draft = null;
      }
      if (!mounted) return;
      _applyDetail(detail, draft);
      _syncFloatSuppression(detail);
      setState(() {
        _detail = detail;
        _error = null;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      _floatSuppression.stop();
      setState(() {
        _error = apiErrorMessage(error);
        _loading = false;
      });
    }
  }

  /// 作业还能编辑时，答案页上不能留着小青入口；交卷/批改后恢复。
  void _syncFloatSuppression(HomeworkDetail detail) {
    if (detail.canEdit) {
      _floatSuppression.start();
    } else {
      _floatSuppression.stop();
    }
  }

  void _applyDetail(HomeworkDetail detail, HomeworkDraft? draft) {
    _answers.clear();
    _nameController.text = '';
    final HomeworkSubmission? submission = detail.mySubmission;
    if (draft != null) {
      _answers.addAll(draft.answers);
      _nameController.text = draft.name;
    } else if (submission != null) {
      for (final HomeworkAnswer answer in submission.answers) {
        if (answer.answer.trim().isNotEmpty) {
          _answers[answer.questionId] = answer.answer;
        }
      }
      _nameController.text = submission.name ?? '';
    }
    for (final HomeworkQuestion question in detail.questions) {
      if (question.isEssay) {
        final TextEditingController controller = _essayControllers.putIfAbsent(
          question.id,
          () => TextEditingController(),
        );
        controller.text = _answers[question.id] ?? '';
      }
    }
  }

  void _scheduleDraftSave() {
    if (_detail?.canEdit != true) return;
    _draftTimer?.cancel();
    _draftTimer = Timer(const Duration(milliseconds: 600), () {
      unawaited(_saveDraftNow());
    });
  }

  Future<void> _saveDraftNow() async {
    final HomeworkDetail? detail = _detail;
    if (detail == null || !detail.canEdit) return;
    await HomeworkDraftStore.write(
      HomeworkDraft(
        homeworkId: detail.id,
        submissionId: detail.mySubmission?.id ?? 0,
        name: _nameController.text,
        answers: Map<int, String>.of(_answers),
        savedAt: DateTime.now(),
      ),
    );
  }

  Future<void> _submit() async {
    final HomeworkDetail? detail = _detail;
    if (detail == null || _busy) return;
    final String name = _nameController.text.trim();
    if (name.isEmpty) {
      _snack(tr('请先填写姓名'));
      return;
    }
    for (int i = 0; i < detail.questions.length; i += 1) {
      final HomeworkQuestion question = detail.questions[i];
      if ((_answers[question.id] ?? '').trim().isEmpty) {
        _snack(
          tr('第 ${i + 1} 题还没有作答', 'Question ${i + 1} is not answered yet'),
        );
        return;
      }
    }
    final bool confirmed = await _confirm(
      title: detail.isReturned ? tr('重新提交这份作业？') : tr('提交这份作业？'),
      message: detail.isReturned
          ? tr('重新提交后组织者会按新的答案重新批改。提交之后不能再改，除非组织者再发回修正。')
          : tr('提交后组织者才能看到你的答案，提交之后不能再改；组织者批改后可以发回修正。'),
      confirmLabel: detail.isReturned ? tr('重新提交') : tr('提交'),
    );
    if (!confirmed) return;
    setState(() => _busy = true);
    try {
      await Api.submitHomework(
        detail.id,
        name: name,
        answers: Map<int, String>.of(_answers),
      );
      await HomeworkDraftStore.clear(detail.id);
      if (!mounted) return;
      setState(() => _busy = false);
      await _load();
      // 交完就不用再提醒截止了，重新排一遍
      unawaited(ReminderScheduler.instance.sync());
      if (!mounted) return;
      _snack(tr('已提交，等组织者批改'));
    } catch (error) {
      if (!mounted) return;
      setState(() => _busy = false);
      _snack(apiErrorMessage(error));
    }
  }

  Future<bool> _confirm({
    required String title,
    required String message,
    required String confirmLabel,
  }) async {
    final bool? result = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(tr('取消')),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(confirmLabel),
          ),
        ],
      ),
    );
    return result == true;
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('作业'))),
      body: _body(),
    );
  }

  Widget _body() {
    if (_loading) {
      return const ListSkeleton(count: 4);
    }
    if (_error != null) {
      return ErrorView(
        message: _error!,
        onRetry: () {
          setState(() {
            _loading = true;
            _error = null;
          });
          _load();
        },
      );
    }
    final HomeworkDetail detail = _detail!;
    final HomeworkSubmission? submission = detail.mySubmission;
    final bool canEdit = detail.canEdit;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 34),
      children: <Widget>[
        Text(
          detail.title,
          style: const TextStyle(
            fontSize: 25,
            height: 1.35,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 10,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: <Widget>[
            Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(
                  Icons.event_outlined,
                  size: 16,
                  color: context.colors.textSecondary,
                ),
                const SizedBox(width: 6),
                Text(
                  tr(
                    '截止 ${dateTimeLabel(detail.dueAt)}',
                    'Due ${dateTimeLabel(detail.dueAt)}',
                  ),
                  style: TextStyle(
                    fontSize: 12.5,
                    color: context.colors.textSecondary,
                  ),
                ),
              ],
            ),
            _statusChip(detail),
          ],
        ),
        if (detail.isReturned) ...<Widget>[
          const SizedBox(height: 16),
          _Banner(
            color: context.colors.accent,
            icon: Icons.edit_outlined,
            text: tr('组织者发回修正：改完记得重新提交，提交后组织者会重新批改。'),
          ),
        ],
        if (!canEdit && submission == null && detail.duePassed) ...<Widget>[
          const SizedBox(height: 16),
          _Banner(
            color: context.colors.warning,
            icon: Icons.lock_clock_outlined,
            text: tr('已经过了截止时间，这份作业不能再填写或提交了。'),
          ),
        ],
        if (detail.description != null) ...<Widget>[
          const SizedBox(height: 18),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: context.colors.surface,
              borderRadius: AppRadius.card,
            ),
            child: Text(
              detail.description!,
              style: const TextStyle(fontSize: 14.5, height: 1.7),
            ),
          ),
        ],
        const SizedBox(height: 22),
        if (canEdit) ...<Widget>[
          Text(
            tr('你的姓名', 'Your name'),
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _nameController,
            maxLength: 40,
            textInputAction: TextInputAction.done,
            onChanged: (_) => _scheduleDraftSave(),
            decoration: InputDecoration(
              hintText: tr('请填写姓名', 'Enter your name'),
              counterText: '',
              filled: true,
              fillColor: context.colors.surface,
              contentPadding: EdgeInsets.symmetric(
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
          ),
          const SizedBox(height: 22),
        ] else if (submission?.name != null) ...<Widget>[
          Row(
            children: <Widget>[
              Icon(
                Icons.person_outline,
                size: 16,
                color: context.colors.textSecondary,
              ),
              const SizedBox(width: 6),
              Text(
                tr(
                  '姓名：${submission?.name ?? ''}',
                  'Name: ${submission?.name ?? ''}',
                ),
                style: TextStyle(
                  fontSize: 13,
                  color: context.colors.textSecondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 22),
        ],
        if (detail.questions.isEmpty)
          SizedBox(
            height: 180,
            child: EmptyView(
              text: tr('这份作业还没有题目'),
              icon: Icons.edit_note,
            ),
          )
        else
          for (int i = 0; i < detail.questions.length; i += 1)
            _questionCard(detail, detail.questions[i], i),
        if (canEdit) ...<Widget>[
          const SizedBox(height: 10),
          FilledButton(
            onPressed: _busy ? null : _submit,
            child: Text(detail.isReturned ? tr('重新提交') : tr('提交作业')),
          ),
          const SizedBox(height: 12),
          Text(
            tr('草稿会自动保存在这台手机上，提交之前组织者看不到。'),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12,
              height: 1.5,
              color: context.colors.textSecondary,
            ),
          ),
        ] else ...<Widget>[
          const SizedBox(height: 10),
          if (submission?.isSubmitted == true)
            Text(
              tr('已提交，等组织者批改。'),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                color: context.colors.textSecondary,
              ),
            )
          else if (submission?.isGraded == true)
            Text(
              tr('组织者已经批改完成，这份作业不能再修改。'),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                color: context.colors.textSecondary,
              ),
            ),
        ],
      ],
    );
  }

  Widget _statusChip(HomeworkDetail detail) {
    final HomeworkSubmission? submission = detail.mySubmission;
    String text;
    Color color;
    if (submission?.isGraded == true) {
      text = tr('已批改');
      color = context.colors.accent;
    } else if (submission?.isReturned == true) {
      text = tr('已发回修正');
      color = context.colors.warning;
    } else if (submission?.isSubmitted == true) {
      text = tr('已提交，待批改');
      color = context.colors.info;
    } else if (detail.duePassed) {
      text = tr('已截止');
      color = context.colors.textSecondary;
    } else {
      text = tr('未提交');
      color = context.colors.textSecondary;
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: const BorderRadius.all(Radius.circular(20)),
      ),
      child: Text(text, style: TextStyle(fontSize: 11.5, color: color)),
    );
  }

  Widget _questionCard(
    HomeworkDetail detail,
    HomeworkQuestion question,
    int index,
  ) {
    final bool canEdit = detail.canEdit;
    final String answer = _answers[question.id] ?? '';
    final HomeworkAnswer? feedback = _feedbackFor(question.id);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(16, 15, 16, 16),
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: AppRadius.card,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            tr('第 ${index + 1} 题', 'Question ${index + 1}'),
            style: TextStyle(
              fontSize: 11.5,
              letterSpacing: 0.6,
              color: context.colors.textSecondary,
            ),
          ),
          const SizedBox(height: 7),
          SelectableText(
            question.prompt,
            style: const TextStyle(
              fontSize: 15.5,
              height: 1.6,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 14),
          if (question.isEssay)
            _essayAnswer(question, canEdit, answer)
          else
            ...question.options.map(
              (String option) => _optionTile(question, option, canEdit),
            ),
          if (feedback != null) _feedbackBox(feedback),
        ],
      ),
    );
  }

  Widget _essayAnswer(HomeworkQuestion question, bool canEdit, String answer) {
    if (!canEdit) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(13),
        decoration: BoxDecoration(
          color: context.colors.surfaceHigh,
          borderRadius: AppRadius.cover,
        ),
        child: SelectableText(
          answer.trim().isEmpty ? tr('（没有作答）', '(no answer)') : answer,
          style: TextStyle(
            fontSize: 14.5,
            height: 1.7,
            color: answer.trim().isEmpty
                ? context.colors.textSecondary
                : context.colors.textPrimary,
            fontStyle: answer.trim().isEmpty
                ? FontStyle.italic
                : FontStyle.normal,
          ),
        ),
      );
    }
    final TextEditingController controller = _essayControllers.putIfAbsent(
      question.id,
      () => TextEditingController(text: answer),
    );
    return TextField(
      controller: controller,
      minLines: 5,
      maxLines: 10,
      keyboardType: TextInputType.multiline,
      style: const TextStyle(fontSize: 15, height: 1.7),
      onChanged: (String value) {
        _answers[question.id] = value;
        _scheduleDraftSave();
      },
      decoration: InputDecoration(
        hintText: tr('把答案写在这里', 'Write your answer here'),
        filled: true,
        fillColor: context.colors.surfaceHigh,
        contentPadding: EdgeInsets.all(15),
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

  Widget _optionTile(HomeworkQuestion question, String option, bool canEdit) {
    final bool selected = _answers[question.id] == option;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: selected
            ? context.colors.accent.withValues(alpha: 0.10)
            : context.colors.surfaceHigh,
        borderRadius: AppRadius.cover,
        child: InkWell(
          borderRadius: AppRadius.cover,
          onTap: canEdit
              ? () {
                  setState(() => _answers[question.id] = option);
                  _scheduleDraftSave();
                }
              : null,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 13),
            decoration: BoxDecoration(
              borderRadius: AppRadius.cover,
              border: Border.all(
                color: selected
                    ? context.colors.accent.withValues(alpha: 0.65)
                    : context.colors.divider,
              ),
            ),
            child: Row(
              children: <Widget>[
                Container(
                  width: 20,
                  height: 20,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: selected
                        ? context.colors.accent
                        : Colors.transparent,
                    border: Border.all(
                      color: selected
                          ? context.colors.accent
                          : context.colors.textSecondary,
                      width: 1.5,
                    ),
                  ),
                  child: selected
                      ? Icon(
                          Icons.check,
                          size: 13,
                          color: context.colors.onAccent,
                        )
                      : null,
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Text(
                    option,
                    style: const TextStyle(fontSize: 14.5, height: 1.5),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  HomeworkAnswer? _feedbackFor(int questionId) {
    final List<HomeworkAnswer> answers =
        _detail?.mySubmission?.answers ?? const <HomeworkAnswer>[];
    for (final HomeworkAnswer answer in answers) {
      if (answer.questionId != questionId) continue;
      final bool hasScore = (answer.score ?? '').trim().isNotEmpty;
      final bool hasComment = (answer.comment ?? '').trim().isNotEmpty;
      if (hasScore || hasComment) return answer;
    }
    return null;
  }

  Widget _feedbackBox(HomeworkAnswer feedback) {
    final String score = (feedback.score ?? '').trim();
    final String comment = (feedback.comment ?? '').trim();
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 14),
      padding: const EdgeInsets.fromLTRB(12, 11, 12, 12),
      decoration: BoxDecoration(
        color: context.colors.accent.withValues(alpha: 0.08),
        borderRadius: AppRadius.cover,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Text(
                tr('组织者批改', 'Organizer feedback'),
                style: TextStyle(
                  fontSize: 11.5,
                  color: context.colors.accent,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (score.isNotEmpty) ...<Widget>[
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: context.colors.accent.withValues(alpha: 0.16),
                    borderRadius: const BorderRadius.all(Radius.circular(20)),
                  ),
                  child: Text(
                    score,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: context.colors.accent,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ],
          ),
          if (comment.isNotEmpty) ...<Widget>[
            const SizedBox(height: 6),
            Text(comment, style: const TextStyle(fontSize: 14, height: 1.65)),
          ],
        ],
      ),
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({required this.color, required this.icon, required this.text});

  final Color color;
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(13, 11, 13, 12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: AppRadius.cover,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(icon, size: 17, color: color),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              text,
              style: TextStyle(fontSize: 12.5, height: 1.6, color: color),
            ),
          ),
        ],
      ),
    );
  }
}
