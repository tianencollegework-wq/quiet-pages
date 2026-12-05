import 'dart:async';

import 'package:flutter/material.dart';

import '../data/api.dart';
import '../data/app_language.dart';
import '../data/models.dart';
import '../data/screen_guard.dart';
import '../data/xiaoqing_float_state.dart';
import '../theme/app_theme.dart';
import '../widgets/app_widgets.dart';
import 'quiz_review_page.dart';

enum _Stage { loading, error, intro, answering, done, locked }

/// 一次测验的完整流程：
/// 填姓名 → 一题一屏 → 交卷（不能查看/修改/重做）。
/// 答题时离开超过 5 秒、或者尝试截屏，都会锁定这次作答。
class QuizPage extends StatefulWidget {
  const QuizPage({super.key, required this.quizId});

  final int quizId;

  @override
  State<QuizPage> createState() => _QuizPageState();
}

class _QuizPageState extends State<QuizPage> with WidgetsBindingObserver {
  static const Duration _lockAfter = Duration(seconds: 5);

  QuizDetail? _detail;
  _Stage _stage = _Stage.loading;
  String? _error;

  final TextEditingController _nameController = TextEditingController();
  final Map<int, TextEditingController> _essayControllers =
      <int, TextEditingController>{};
  final Map<int, String> _answers = <int, String>{};
  int _index = 0;
  bool _busy = false;
  bool _lockSent = false;
  final XiaoqingFloatSuppression _floatSuppression =
      XiaoqingFloatSuppression();
  String _lockReason = '离开应用';
  String? _nameError;
  DateTime? _leftAt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ScreenGuard.addScreenshotListener(_onScreenshot);
    unawaited(ScreenGuard.enable());
    _load();
  }

  @override
  void dispose() {
    _floatSuppression.dispose();
    WidgetsBinding.instance.removeObserver(this);
    ScreenGuard.removeScreenshotListener(_onScreenshot);
    unawaited(_saveOnLeave());
    unawaited(ScreenGuard.disable());
    for (final TextEditingController controller in _essayControllers.values) {
      controller.dispose();
    }
    _nameController.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------ 读取与状态

  Future<void> _load() async {
    try {
      final QuizDetail detail = await Api.quiz(widget.quizId);
      if (!mounted) return;
      _applyDetail(detail);
      _floatSuppression.stop();
      setState(() {
        _detail = detail;
        _stage = _stageFor(detail);
        _error = null;
      });
    } catch (error) {
      if (!mounted) return;
      _floatSuppression.stop();
      setState(() {
        _error = apiErrorMessage(error);
        _stage = _Stage.error;
      });
    }
  }

  void _applyDetail(QuizDetail detail) {
    final QuizSubmission? submission = detail.mySubmission;
    _answers.clear();
    if (submission != null && !submission.isDone) {
      for (final QuizAnswerInfo answer in submission.answers) {
        if (answer.answer.trim().isNotEmpty) {
          _answers[answer.questionId] = answer.answer;
        }
      }
    }
    for (final MapEntry<int, TextEditingController> entry
        in _essayControllers.entries) {
      entry.value.text = _answers[entry.key] ?? '';
    }
    // 已经写了一半的（包括被锁定后解锁的）还是同一个人，名字直接带出来，不用再填一遍
    final bool resuming = submission != null && !submission.isDone;
    _nameController.text = resuming ? (submission.name ?? '') : '';
    _nameError = null;
    _index = _firstUnanswered(detail.questions);
    _lockSent = submission?.isLocked ?? false;
  }

  _Stage _stageFor(QuizDetail detail) {
    final QuizSubmission? submission = detail.mySubmission;
    if (submission == null) return _Stage.intro;
    if (submission.isLocked) return _Stage.locked;
    if (submission.isDone) return _Stage.done;
    return _Stage.intro;
  }

  int _firstUnanswered(List<QuizQuestion> questions) {
    for (int i = 0; i < questions.length; i += 1) {
      if ((_answers[questions[i].id] ?? '').trim().isEmpty) return i;
    }
    return 0;
  }

  Future<void> _refreshResult() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final QuizDetail detail = await Api.quiz(widget.quizId);
      if (!mounted) return;
      _applyDetail(detail);
      _floatSuppression.stop();
      setState(() {
        _detail = detail;
        _stage = _stageFor(detail);
        _busy = false;
        _error = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _busy = false);
      _snack(apiErrorMessage(error));
    }
  }

  // ------------------------------------------------------------ 生命周期防护

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_stage != _Stage.answering) return;
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden) {
      _leftAt ??= DateTime.now();
      return;
    }
    if (state == AppLifecycleState.resumed) {
      final DateTime? leftAt = _leftAt;
      _leftAt = null;
      if (leftAt == null) return;
      if (DateTime.now().difference(leftAt) >= _lockAfter) {
        unawaited(_lock('离开应用'));
      }
    }
  }

  void _onScreenshot() {
    if (!mounted || _stage != _Stage.answering) return;
    unawaited(_lock('截屏'));
  }

  Future<void> _lock(String reason) async {
    if (_lockSent || _busy) return;
    final QuizDetail? detail = _detail;
    if (detail == null) return;
    _lockSent = true;
    _floatSuppression.stop();
    setState(() {
      _lockReason = reason;
      _stage = _Stage.locked;
    });
    try {
      await Api.lockQuiz(
        detail.id,
        name: _nameController.text.trim(),
        answers: Map<int, String>.of(_answers),
        reason: reason,
      );
    } on ApiException catch (error) {
      if (!mounted) return;
      // 已经在别处交掉了：按已提交处理，别把锁定页挂在这里
      if (error.status == 409) await _load();
    } catch (_) {
      // 断网时先本地锁定；重新打开会拿后端的草稿状态
    }
  }

  Future<void> _saveOnLeave() async {
    final QuizDetail? detail = _detail;
    if (detail == null || _stage != _Stage.answering || _busy || _lockSent) {
      return;
    }
    final String name = _nameController.text.trim();
    if (name.isEmpty) return;
    try {
      await Api.saveQuizProgress(
        detail.id,
        name: name,
        answers: Map<int, String>.of(_answers),
      );
    } catch (_) {
      // 离开时存不上不影响当下；下次进来从头写
    }
  }

  Future<void> _autosave() async {
    final QuizDetail? detail = _detail;
    if (detail == null || _lockSent) return;
    try {
      await Api.saveQuizProgress(
        detail.id,
        name: _nameController.text.trim(),
        answers: Map<int, String>.of(_answers),
      );
    } on ApiException catch (error) {
      if (!mounted) return;
      if (error.status == 423 || error.status == 409) {
        await _load();
      }
    } catch (_) {
      // 网络不稳定先继续答，交卷时会再试
    }
  }

  // ------------------------------------------------------------ 操作

  void _start() {
    final QuizDetail? detail = _detail;
    if (detail == null) return;
    final String name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(() => _nameError = tr('请先填写姓名'));
      return;
    }
    if (detail.questions.isEmpty) {
      _snack(tr('这个测验还没有题目'));
      return;
    }
    _floatSuppression.start();
    setState(() {
      _nameError = null;
      _index = _firstUnanswered(detail.questions);
      _stage = _Stage.answering;
    });
  }

  void _previous() {
    if (_index <= 0) return;
    setState(() => _index -= 1);
  }

  Future<void> _nextOrSubmit() async {
    final QuizDetail? detail = _detail;
    if (detail == null || _busy) return;
    final QuizQuestion question = detail.questions[_index];
    final String value = (_answers[question.id] ?? '').trim();
    if (value.isEmpty) {
      _snack(
        question.isEssay
            ? tr('先写点内容再继续')
            : tr('选一个答案再继续'),
      );
      return;
    }
    if (_index < detail.questions.length - 1) {
      setState(() => _index += 1);
      unawaited(_autosave());
      return;
    }
    final bool confirmed = await _confirm(
      title: tr('提交这份测验？'),
      message: tr('提交后不能查看自己的答案，也不能修改或重做。确定现在提交吗？'),
      confirmLabel: tr('提交'),
    );
    if (confirmed) await _submit();
  }

  Future<void> _submit() async {
    final QuizDetail? detail = _detail;
    if (detail == null || _busy) return;
    final String typedName = _nameController.text.trim();
    final String name = typedName.isEmpty
        ? (detail.mySubmission?.name ?? '')
        : typedName;
    if (name.isEmpty) {
      _snack(tr('请先填写姓名'));
      _floatSuppression.stop();
      setState(() => _stage = _Stage.intro);
      return;
    }
    setState(() => _busy = true);
    try {
      await Api.submitQuiz(
        detail.id,
        name: name,
        answers: Map<int, String>.of(_answers),
      );
      if (!mounted) return;
      _floatSuppression.stop();
      setState(() {
        _busy = false;
        _stage = _Stage.done;
        _detail = QuizDetail(
          id: detail.id,
          title: detail.title,
          description: detail.description,
          publishedAt: detail.publishedAt,
          questionCount: detail.questionCount,
          mySubmission: QuizSubmission(
            id: detail.mySubmission?.id ?? 0,
            name: name,
            status: 'submitted',
            submittedAt: DateTime.now(),
          ),
        );
      });
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() => _busy = false);
      if (error.status == 409) {
        await _load();
        return;
      }
      _snack(apiErrorMessage(error));
    } catch (error) {
      if (!mounted) return;
      setState(() => _busy = false);
      _snack(apiErrorMessage(error));
    }
  }

  Future<void> _restart() async {
    final QuizDetail? detail = _detail;
    if (detail == null || _busy) return;
    final bool confirmed = await _confirm(
      title: tr('清空重做？'),
      message: tr('已经写的内容会全部删除，从第一题重新开始。重做次数不限。'),
      confirmLabel: tr('清空重做'),
    );
    if (!confirmed) return;
    setState(() => _busy = true);
    try {
      await Api.restartQuiz(detail.id);
      if (!mounted) return;
      for (final TextEditingController controller in _essayControllers.values) {
        controller.dispose();
      }
      _essayControllers.clear();
      _answers.clear();
      _nameController.clear();
      _floatSuppression.stop();
      setState(() {
        _busy = false;
        _lockSent = false;
        _index = 0;
        _nameError = null;
        _stage = _Stage.intro;
        _detail = QuizDetail(
          id: detail.id,
          title: detail.title,
          description: detail.description,
          publishedAt: detail.publishedAt,
          questionCount: detail.questions.length,
          questions: detail.questions,
        );
      });
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() => _busy = false);
      _snack(apiErrorMessage(error));
    } catch (error) {
      if (!mounted) return;
      setState(() => _busy = false);
      _snack(apiErrorMessage(error));
    }
  }

  Future<void> _submitLocked() async {
    final bool confirmed = await _confirm(
      title: tr('直接提交？'),
      message: tr('没写完的题会按空着提交。提交后不能查看答案，也不能修改。'),
      confirmLabel: tr('直接提交'),
    );
    if (confirmed) await _submit();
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

  // ------------------------------------------------------------ 界面

  @override
  Widget build(BuildContext context) {
    final int total = _detail?.questions.length ?? 0;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          _stage == _Stage.answering
              ? tr(
                  '第 ${_index + 1} / $total 题',
                  'Question ${_index + 1} / $total',
                )
              : tr('测验'),
        ),
      ),
      body: _body(),
    );
  }

  Widget _body() {
    switch (_stage) {
      case _Stage.loading:
        // 和其他页面一样先给骨架屏，不要整页只剩一个转圈
        return const ListSkeleton(count: 3);
      case _Stage.error:
        return ErrorView(
          message: _error ?? tr('测验暂时打不开'),
          onRetry: () {
            setState(() {
              _stage = _Stage.loading;
              _error = null;
            });
            _load();
          },
        );
      case _Stage.intro:
        return _introBody(_detail!);
      case _Stage.answering:
        return _answeringBody(_detail!);
      case _Stage.locked:
        return _lockedBody(_detail!);
      case _Stage.done:
        return _doneBody(_detail!);
    }
  }

  Widget _introBody(QuizDetail detail) {
    final QuizSubmission? submission = detail.mySubmission;
    final bool resuming = submission?.isDraft == true;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
      children: <Widget>[
        Text(
          detail.title,
          style: const TextStyle(
            fontSize: 26,
            height: 1.3,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: <Widget>[
            Icon(
              Icons.assignment_outlined,
              size: 15,
              color: context.colors.textSecondary,
            ),
            const SizedBox(width: 6),
            Text(
              tr(
                '共 ${detail.questions.length} 题',
                '${detail.questions.length} questions',
              ),
              style: TextStyle(
                fontSize: 13,
                color: context.colors.textSecondary,
              ),
            ),
          ],
        ),
        if (detail.description != null) ...<Widget>[
          const SizedBox(height: 20),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: context.colors.surface,
              borderRadius: AppRadius.card,
            ),
            child: Text(
              detail.description!,
              style: const TextStyle(fontSize: 14.5, height: 1.65),
            ),
          ),
        ],
        if (resuming) ...<Widget>[
          const SizedBox(height: 14),
          Text(
            tr('上次写到一半，接着写就行。'),
            style: TextStyle(
              fontSize: 13,
              color: context.colors.accent.withValues(alpha: 0.9),
            ),
          ),
        ],
        const SizedBox(height: 26),
        Text(
          tr('你的姓名', 'Your name'),
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _nameController,
          maxLength: 40,
          textInputAction: TextInputAction.done,
          onChanged: (_) {
            if (_nameError != null) setState(() => _nameError = null);
          },
          decoration: InputDecoration(
            hintText: tr('请填写姓名', 'Enter your name'),
            counterText: '',
            errorText: _nameError,
            filled: true,
            fillColor: context.colors.surface,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 15,
            ),
            border: const OutlineInputBorder(
              borderRadius: AppRadius.cover,
              borderSide: BorderSide.none,
            ),
            enabledBorder: const OutlineInputBorder(
              borderRadius: AppRadius.cover,
              borderSide: BorderSide.none,
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: AppRadius.cover,
              borderSide: BorderSide(color: context.colors.accent),
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          tr('姓名只会用来对作业，不会公开。'),
          style: TextStyle(fontSize: 12, color: context.colors.textSecondary),
        ),
        const SizedBox(height: 26),
        FilledButton(
          onPressed: _busy ? null : _start,
          child: Text(resuming ? tr('继续作答') : tr('开始作答')),
        ),
        const SizedBox(height: 15),
        Text(
          tr('开始后请留在本页。离开超过 5 秒或尝试截屏，作答会被锁定。'),
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 12,
            height: 1.5,
            color: context.colors.textSecondary,
          ),
        ),
      ],
    );
  }

  Widget _answeringBody(QuizDetail detail) {
    final QuizQuestion question = detail.questions[_index];
    final int total = detail.questions.length;
    return Column(
      children: <Widget>[
        LinearProgressIndicator(
          value: (_index + 1) / total,
          minHeight: 3,
          backgroundColor: context.colors.surfaceHigh,
          color: context.colors.accent,
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 22, 20, 24),
            children: <Widget>[
              Text(
                tr(
                  '第 ${_index + 1} / $total 题',
                  'Question ${_index + 1} / $total',
                ),
                style: TextStyle(
                  fontSize: 12,
                  letterSpacing: 0.5,
                  color: context.colors.textSecondary,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                question.prompt,
                style: const TextStyle(
                  fontSize: 19,
                  height: 1.65,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 22),
              if (question.isEssay)
                _essayField(question)
              else
                ...question.options.map(
                  (String option) => _optionTile(question, option),
                ),
            ],
          ),
        ),
        Container(
          decoration: BoxDecoration(
            color: context.colors.bar,
            border: Border(top: BorderSide(color: context.colors.divider)),
          ),
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
              child: Row(
                children: <Widget>[
                  if (_index > 0) ...<Widget>[
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _busy ? null : _previous,
                        child: Text(tr('上一题')),
                      ),
                    ),
                    const SizedBox(width: 10),
                  ],
                  Expanded(
                    flex: 2,
                    child: FilledButton(
                      onPressed: _busy ? null : _nextOrSubmit,
                      child: Text(
                        _index == total - 1 ? tr('提交') : tr('下一题'),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _optionTile(QuizQuestion question, String option) {
    final bool selected = _answers[question.id] == option;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: selected
            ? context.colors.accent.withValues(alpha: 0.10)
            : context.colors.surface,
        borderRadius: AppRadius.card,
        child: InkWell(
          borderRadius: AppRadius.card,
          onTap: () => setState(() => _answers[question.id] = option),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
            decoration: BoxDecoration(
              borderRadius: AppRadius.card,
              border: Border.all(
                color: selected
                    ? context.colors.accent.withValues(alpha: 0.65)
                    : context.colors.divider,
              ),
            ),
            child: Row(
              children: <Widget>[
                Container(
                  width: 22,
                  height: 22,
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
                          size: 14,
                          color: context.colors.onAccent,
                        )
                      : null,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    option,
                    style: const TextStyle(fontSize: 15, height: 1.5),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _essayField(QuizQuestion question) {
    final TextEditingController controller = _essayControllers.putIfAbsent(
      question.id,
      () => TextEditingController(text: _answers[question.id] ?? ''),
    );
    return TextField(
      controller: controller,
      minLines: 6,
      maxLines: 10,
      keyboardType: TextInputType.multiline,
      // 不要关闭输入建议：部分 Android 中文输入法会因此切成
      // 只能输入字母和数字的安全键盘，简答题就打不了中文。
      enableSuggestions: true,
      autocorrect: true,
      style: const TextStyle(fontSize: 15, height: 1.65),
      onChanged: (String value) => _answers[question.id] = value,
      decoration: InputDecoration(
        hintText: tr('把答案写在这里', 'Write your answer here'),
        filled: true,
        fillColor: context.colors.surface,
        contentPadding: EdgeInsets.all(16),
        border: OutlineInputBorder(
          borderRadius: AppRadius.card,
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: AppRadius.card,
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: AppRadius.card,
          borderSide: BorderSide(color: context.colors.accent),
        ),
      ),
    );
  }

  Widget _lockedBody(QuizDetail detail) {
    final String reason = detail.mySubmission?.lockedReason ?? _lockReason;
    final bool byScreenshot = reason == '截屏';
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 36, 24, 32),
      children: <Widget>[
        Center(
          child: Container(
            width: 74,
            height: 74,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: context.colors.danger.withValues(alpha: 0.12),
            ),
            child: Icon(
              Icons.lock_outline,
              size: 34,
              color: context.colors.danger,
            ),
          ),
        ),
        const SizedBox(height: 22),
        Text(
          tr('作答已锁定'),
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 10),
        Text(
          byScreenshot
              ? tr('测验过程中检测到截屏，这份作答已经锁定。')
              : tr('测验过程中离开页面超过 5 秒，这份作答已经锁定。'),
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 14,
            height: 1.6,
            color: context.colors.textSecondary,
          ),
        ),
        const SizedBox(height: 30),
        FilledButton(
          onPressed: _busy ? null : _restart,
          child: Text(tr('清空重做')),
        ),
        const SizedBox(height: 12),
        OutlinedButton(
          onPressed: _busy ? null : _submitLocked,
          child: Text(tr('直接提交，不能再改')),
        ),
        const SizedBox(height: 22),
        Text(
          tr('需要接着写？请让发布者在后台解除锁定，然后重新打开这个测验。'),
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 12.5,
            height: 1.6,
            color: context.colors.textSecondary,
          ),
        ),
      ],
    );
  }

  Widget _doneBody(QuizDetail detail) {
    final QuizSubmission? submission = detail.mySubmission;
    final bool graded = submission?.isGraded == true;
    final String? grade = submission?.grade;
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 34, 24, 32),
      children: <Widget>[
        Center(
          child: Container(
            width: 78,
            height: 78,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color:
                  (graded
                          ? context.colors.accent
                          : context.colors.textSecondary)
                      .withValues(alpha: 0.12),
            ),
            child: Icon(
              graded ? Icons.check_rounded : Icons.hourglass_top_rounded,
              size: 36,
              color: graded
                  ? context.colors.accent
                  : context.colors.textSecondary,
            ),
          ),
        ),
        const SizedBox(height: 22),
        Text(
          graded ? tr('已批改') : tr('已提交，待批改'),
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
        ),
        if (graded && grade != null) ...<Widget>[
          const SizedBox(height: 18),
          Center(
            child: Text(
              grade,
              style: TextStyle(
                fontSize: 44,
                height: 1.1,
                fontWeight: FontWeight.w700,
                color: context.colors.accent,
              ),
            ),
          ),
          Center(
            child: Text(
              tr('成绩', 'Grade'),
              style: TextStyle(
                fontSize: 12,
                color: context.colors.textSecondary,
              ),
            ),
          ),
        ],
        const SizedBox(height: 18),
        Text(
          detail.title,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 14,
            height: 1.5,
            color: context.colors.textSecondary,
          ),
        ),
        if (submission?.comment != null) ...<Widget>[
          const SizedBox(height: 22),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: context.colors.surface,
              borderRadius: AppRadius.card,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  tr('评语', 'Comment'),
                  style: TextStyle(
                    fontSize: 12,
                    color: context.colors.textSecondary,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  submission!.comment!,
                  style: const TextStyle(fontSize: 14.5, height: 1.65),
                ),
              ],
            ),
          ),
        ],
        if (detail.review.isNotEmpty) ...<Widget>[
          const SizedBox(height: 22),
          OutlinedButton.icon(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (BuildContext context) =>
                    QuizReviewPage(title: detail.title, items: detail.review),
              ),
            ),
            icon: const Icon(Icons.assignment_outlined, size: 18),
            label: Text(tr('查看题目')),
          ),
        ],
        const SizedBox(height: 22),
        Text(
          detail.review.isNotEmpty
              ? tr('题目、你的作答和参考答案都可以在上面查看。')
              : tr('提交后不能查看自己的答案，也不能修改或重做。'),
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 12.5,
            height: 1.6,
            color: context.colors.textSecondary,
          ),
        ),
        const SizedBox(height: 28),
        if (!graded) ...<Widget>[
          OutlinedButton(
            onPressed: _busy ? null : _refreshResult,
            child: Text(_busy ? tr('正在刷新…') : tr('刷新成绩')),
          ),
          const SizedBox(height: 12),
        ],
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(tr('返回课堂')),
        ),
      ],
    );
  }
}
