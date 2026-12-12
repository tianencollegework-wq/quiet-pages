import 'package:barcode_widget/barcode_widget.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/api.dart';
import '../data/app_language.dart';
import '../data/format.dart';
import '../data/models.dart';
import '../data/xiaoqing_float_state.dart';
import '../theme/app_theme.dart';
import '../widgets/app_widgets.dart';

/// 一张入场券：一张票管一家人，门口出示二维码让签到员扫。
/// 票号也是搜索用的编号，二维码、条形码、下方的字都是同一个票号。
class TicketPage extends StatefulWidget {
  const TicketPage({super.key, required this.eventId});

  final int eventId;

  @override
  State<TicketPage> createState() => _TicketPageState();
}

class _TicketPageState extends State<TicketPage> {
  /// 票面要干净，也别让悬浮小青挡住二维码。
  final XiaoqingFloatSuppression _float = XiaoqingFloatSuppression();
  ClassEventDetail? _detail;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _float.start();
    _load();
  }

  @override
  void dispose() {
    _float.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final ClassEventDetail detail = await Api.event(widget.eventId);
      if (!mounted) return;
      setState(() {
        _detail = detail;
        _error = null;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = apiErrorMessage(error);
        _loading = false;
      });
    }
  }

  void _snack(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _copyCode(String code) async {
    await Clipboard.setData(ClipboardData(text: code));
    if (!mounted) return;
    _snack(tr('票号已复制', 'Code copied'));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('入场券', 'Ticket')),
        actions: <Widget>[
          IconButton(
            onPressed: () {
              setState(() => _loading = true);
              _load();
            },
            icon: const Icon(Icons.refresh),
            tooltip: tr('刷新'),
          ),
        ],
      ),
      body: _body(),
    );
  }

  Widget _body() {
    if (_loading) return const ListSkeleton(count: 2);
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
    final ClassEventDetail detail = _detail!;
    final EventSignup? signup = detail.mySignup;
    if (signup == null) {
      return ErrorView(
        message: tr('这场活动你还没有报名，先报名才会生成入场券。'),
        retryLabel: tr('返回活动', 'Back to event'),
        onRetry: () => Navigator.of(context).maybePop(),
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 36),
      children: <Widget>[
        _ticket(detail, signup),
        const SizedBox(height: 14),
        _notice(detail, signup),
      ],
    );
  }

  /// 结束时间和模型、后台同一套：没填结束时间就按开始后 3 小时。
  bool _hasEnded(ClassEventDetail detail) => detail.hasEnded;

  /// 票下面的一句话：候补、取消、延期、结束都先把话说清楚。
  Widget _notice(ClassEventDetail detail, EventSignup signup) {
    if (detail.isCancelled) {
      return _noteBox(
        context.colors.danger,
        tr('活动已经取消，报名和签到都已关闭。'),
      );
    }
    if (signup.isWaiting) {
      return _noteBox(
        context.colors.info,
        tr('你还在候补名单里，转正后这张票才会生成二维码。'),
      );
    }
    if (detail.isPostponed) {
      return _noteBox(
        context.colors.warning,
        tr(
          '活动已延期，新的时间请留意通知；这张票继续有效。',
          'This event was postponed. Your ticket stays valid for the new date.',
        ),
      );
    }
    if (signup.checkedInAt != null) return const SizedBox.shrink();
    if (_hasEnded(detail)) {
      return _noteBox(
        context.colors.textSecondary,
        tr('活动已经结束了，这张票没有使用。'),
      );
    }
    return Text(
      detail.staffRequired
          ? tr('到门口把这张票给签到员扫一下，同行人跟着一起入场。')
          : tr('已开启自助签到：到场在活动页点「我到了」。把票给签到员扫一下也会记为已核验。'),
      textAlign: TextAlign.center,
      style: TextStyle(
        fontSize: 12.5,
        height: 1.6,
        color: context.colors.textSecondary,
      ),
    );
  }

  Widget _noteBox(Color color, String text) {
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: AppRadius.card,
      ),
      child: Text(
        text,
        style: TextStyle(fontSize: 13, height: 1.6, color: color),
      ),
    );
  }

  /// 不展示二维码时的占位：门口扫了也进不去，不如直接说清楚。
  Widget _blockedCode(ClassEventDetail detail) {
    final Color color = detail.isCancelled
        ? context.colors.danger
        : context.colors.warning;
    return Container(
      width: double.infinity,
      height: 168,
      margin: const EdgeInsets.symmetric(horizontal: 18),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          Icon(
            detail.isCancelled
                ? Icons.event_busy_outlined
                : Icons.hourglass_empty,
            size: 30,
            color: color,
          ),
          const SizedBox(height: 8),
          Text(
            detail.isCancelled
                ? tr('已取消', 'Cancelled')
                : tr('候补中', 'Waitlist'),
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  Widget _ticket(ClassEventDetail detail, EventSignup signup) {
    final String code = signup.ticketCode;
    final bool done = signup.checkedInAt != null;
    // 自助登记的票仍可以给签到员扫，扫完才变成「已核验」
    final bool verified = signup.isVerified;
    // 候补和已取消的票门口扫了也进不去，干脆不给二维码。
    final bool scannable = !detail.isCancelled && !signup.isWaiting;
    final Color accent = context.colors.accent;
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[accent.withValues(alpha: 0.16), context.colors.surface],
        ),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: accent.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 0),
            child: Row(
              children: <Widget>[
                Text(
                  tr('青椒味 · QJW', 'QJW'),
                  style: TextStyle(
                    fontSize: 11.5,
                    letterSpacing: 1.6,
                    fontWeight: FontWeight.w700,
                    color: context.colors.textSecondary,
                  ),
                ),
                const Spacer(),
                _statusPill(detail, signup),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  detail.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 21,
                    height: 1.35,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                _line(
                  Icons.schedule_outlined,
                  eventTimeLabel(detail.startsAt, detail.endsAt),
                ),
                if (detail.navigationText.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 5),
                  _line(Icons.place_outlined, detail.place ?? detail.navigationText),
                ],
              ],
            ),
          ),
          _perforation(),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        signup.name,
                        style: const TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        tr('共 ${signup.people} 人', '${signup.people} people'),
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: accent,
                        ),
                      ),
                    ),
                  ],
                ),
                if (signup.guests.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 7),
                  Text(
                    tr('同行：', 'With: ') +
                        signup.guests.join(tr('、', ', ')),
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.5,
                      color: context.colors.textSecondary,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
          if (!scannable)
            _blockedCode(detail)
          else
            Center(
              child: SizedBox(
                width: 236,
                height: 236,
                child: Stack(
                  alignment: Alignment.center,
                  clipBehavior: Clip.none,
                  children: <Widget>[
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: code.isEmpty
                          ? SizedBox(
                              width: 208,
                              height: 208,
                              child: Center(
                                child: Text(
                                  tr(
                                    '刷新一下生成票号',
                                    'Refresh to get a code',
                                  ),
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: Color(0xFF777777),
                                  ),
                                ),
                              ),
                            )
                          : Opacity(
                              // 核验过的票把码淡下去，避免重复扫；
                              // 只是自助登记的还要留着给人扫。
                              opacity: verified ? 0.25 : 1,
                              child: BarcodeWidget(
                                barcode: Barcode.qrCode(),
                                data: code,
                                width: 208,
                                height: 208,
                                drawText: false,
                                color: const Color(0xFF111111),
                                backgroundColor: Colors.white,
                              ),
                            ),
                    ),
                    if (verified) _stamp(),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 12),
          Center(
            child: Text(
              code.isEmpty ? '—' : code,
              style: const TextStyle(
                fontSize: 19,
                letterSpacing: 3.4,
                fontWeight: FontWeight.w700,
                fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
              ),
            ),
          ),
          if (code.isNotEmpty) ...<Widget>[
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: SizedBox(
                height: 58,
                child: BarcodeWidget(
                  barcode: Barcode.code39(),
                  data: code,
                  drawText: false,
                  color: context.colors.textPrimary,
                  backgroundColor: Colors.transparent,
                ),
              ),
            ),
          ],
          const SizedBox(height: 14),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 16),
            child: Row(
              children: <Widget>[
                if (done)
                  Icon(
                    verified
                        ? Icons.verified_outlined
                        : Icons.how_to_reg_outlined,
                    size: 18,
                    color: verified ? accent : context.colors.warning,
                  )
                else
                  Icon(
                    Icons.confirmation_number_outlined,
                    size: 18,
                    color: context.colors.textSecondary,
                  ),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    !done
                        ? tr('待入场', 'Not checked in yet')
                        : verified
                        ? tr(
                            '已核验 ${fullDateTimeLabel(signup.checkedInAt)}',
                            'Verified ${fullDateTimeLabel(signup.checkedInAt)}',
                          )
                        : tr(
                            '已登记 ${fullDateTimeLabel(signup.checkedInAt)}',
                            'Registered ${fullDateTimeLabel(signup.checkedInAt)}',
                          ),
                    style: TextStyle(
                      fontSize: 12.5,
                      color: context.colors.textSecondary,
                    ),
                  ),
                ),
                if (code.isNotEmpty)
                  TextButton(
                    onPressed: () => _copyCode(code),
                    child: Text(tr('复制票号', 'Copy code')),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _statusPill(ClassEventDetail detail, EventSignup signup) {
    final String state = detail.isCancelled
        ? 'cancelled'
        : signup.isWaiting
        ? 'waiting'
        : signup.isVerified
        ? 'verified'
        : signup.isSelfRegistered
        ? 'registered'
        : _hasEnded(detail)
        ? 'ended'
        : 'valid';
    final Color color = switch (state) {
      'cancelled' => context.colors.danger,
      'waiting' => context.colors.warning,
      'verified' => context.colors.success,
      'registered' => context.colors.warning,
      'ended' => context.colors.textSecondary,
      _ => context.colors.accent,
    };
    final String label = switch (state) {
      'cancelled' => tr('已取消', 'Cancelled'),
      'waiting' => tr('候补中', 'Waitlist'),
      'verified' => tr('已核验', 'Verified'),
      'registered' => tr('已登记', 'Registered'),
      'ended' => tr('已结束', 'Ended'),
      _ => tr('待入场', 'Valid'),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }

  Widget _stamp() {
    return Transform.rotate(
      angle: -0.26,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
        decoration: BoxDecoration(
          border: Border.all(color: const Color(0xFFD23B2E), width: 3),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(
          tr('已核验', 'Verified'),
          style: const TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.w800,
            letterSpacing: 2,
            color: Color(0xFFD23B2E),
          ),
        ),
      ),
    );
  }

  Widget _line(IconData icon, String text) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Icon(icon, size: 15, color: context.colors.textSecondary),
        const SizedBox(width: 7),
        Expanded(
          child: Text(
            text,
            style: TextStyle(
              fontSize: 13,
              height: 1.5,
              color: context.colors.textSecondary,
            ),
          ),
        ),
      ],
    );
  }

  Widget _perforation() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: SizedBox(
        height: 1,
        width: double.infinity,
        child: CustomPaint(
          painter: _DashPainter(context.colors.divider),
        ),
      ),
    );
  }

}

class _DashPainter extends CustomPainter {
  const _DashPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()
      ..color = color
      ..strokeWidth = 1;
    for (double x = 0; x < size.width; x += 9) {
      canvas.drawLine(Offset(x, 0), Offset(x + 4.5, 0), paint);
    }
  }

  @override
  bool shouldRepaint(_DashPainter oldDelegate) => oldDelegate.color != color;
}
