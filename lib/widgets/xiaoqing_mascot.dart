import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

/// 小青的形象：一颗圆胖青椒。
///
/// 只负责“画”和“动”，不依赖任何页面、接口或业务逻辑，
/// 方便先在 Demo 里看效果，满意后再放进首页入口条 / 聊天页。
enum XiaoqingMood {
  /// 待机：呼吸、重心左右换、偶尔眨眼/东张西望/小跳。
  idle,

  /// 思考：举着放大镜凑到眼前，头顶三个小点。
  thinking,

  /// 待机小动作：捧着一本书看。
  reading,

  /// 待机小动作：举着望远镜看远处。
  watching,

  /// 待机小动作：捧着一杯热咖啡。
  coffee,

  /// 待机小动作：戴着耳机听歌。
  music,

  /// 你在输入：低头看着输入框，像在等你把话说完。
  typing,

  /// 小青在输出：举着小对话气泡，嘴巴一张一合。
  replying,

  /// 开心：眯眼笑、张嘴笑。
  happy,
}

class XiaoqingMascot extends StatefulWidget {
  const XiaoqingMascot({
    super.key,
    this.size = 180,
    this.mood = XiaoqingMood.idle,
    this.lookAt = Offset.zero,
    this.onTap,
    this.animate = true,
  });

  /// 绘制尺寸，正方形。
  final double size;

  final XiaoqingMood mood;

  /// 视线目标，范围 -1 ~ 1（相对它自己的中心）。传手指位置即可。
  final Offset lookAt;

  final VoidCallback? onTap;

  /// 关掉后完全静止（给系统“减少动态效果”留的口子）。
  final bool animate;

  @override
  State<XiaoqingMascot> createState() => _XiaoqingMascotState();
}

class _XiaoqingMascotState extends State<XiaoqingMascot>
    with SingleTickerProviderStateMixin {
  final _Motion _motion = _Motion();
  final ValueNotifier<int> _frame = ValueNotifier<int>(0);
  final math.Random _random = math.Random();

  late final Ticker _ticker;
  Duration _lastTick = Duration.zero;
  Timer? _blinkTimer;
  Timer? _behaviorTimer;
  Timer? _revertTimer;
  Timer? _happyTimer;
  DateTime? _pointerAt;
  bool _happy = false;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick);
    _motion.lookAt(widget.lookAt);
    _pointerAt = DateTime.now();
    if (widget.animate) {
      _ticker.start();
      _scheduleBlink();
      _scheduleBehavior();
    }
  }

  @override
  void didUpdateWidget(covariant XiaoqingMascot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.lookAt != oldWidget.lookAt) {
      _motion.lookAt(widget.lookAt);
      _pointerAt = DateTime.now();
    }
    if (widget.animate != oldWidget.animate) {
      if (widget.animate) {
        _lastTick = Duration.zero;
        _ticker.start();
        _scheduleBlink();
        _scheduleBehavior();
      } else {
        _ticker.stop();
        _blinkTimer?.cancel();
        _behaviorTimer?.cancel();
        _revertTimer?.cancel();
      }
    }
  }

  @override
  void dispose() {
    _blinkTimer?.cancel();
    _behaviorTimer?.cancel();
    _revertTimer?.cancel();
    _happyTimer?.cancel();
    _ticker.dispose();
    _frame.dispose();
    super.dispose();
  }

  void _onTick(Duration elapsed) {
    double dt = (elapsed - _lastTick).inMicroseconds / 1000000;
    _lastTick = elapsed;
    if (dt <= 0) return;
    // 切后台回来时不要一下跳很远。
    if (dt > 0.05) dt = 0.05;
    _motion.step(dt);
    _frame.value++;
  }

  void _scheduleBlink() {
    _blinkTimer?.cancel();
    if (!widget.animate) return;
    _blinkTimer = Timer(
      Duration(milliseconds: 2000 + _random.nextInt(3400)),
      () {
        if (!mounted || !widget.animate) return;
        _motion.startBlink();
        if (_random.nextDouble() < 0.2) {
          Timer(const Duration(milliseconds: 150), () {
            if (mounted) _motion.startBlink();
          });
        }
        _scheduleBlink();
      },
    );
  }

  /// 每隔几秒做一个小动作：张望、歪头、小跳、招手、深呼吸。
  /// 这是“不像循环动画”的关键——节奏和动作都是随机的。
  void _scheduleBehavior() {
    _behaviorTimer?.cancel();
    if (!widget.animate) return;
    _behaviorTimer = Timer(
      Duration(milliseconds: 2800 + _random.nextInt(4600)),
      () {
        if (!mounted || !widget.animate) return;
        _runBehavior();
        _scheduleBehavior();
      },
    );
  }

  void _runBehavior() {
    final bool lookingAtPointer =
        _pointerAt != null &&
        DateTime.now().difference(_pointerAt!).inMilliseconds < 2600;

    switch (_random.nextInt(100)) {
      case < 46:
        // 东张西望：有手指在跟手指，否则随便看一个地方。
        if (lookingAtPointer) {
          _motion.glance(widget.lookAt);
        } else {
          _motion.glance(null, random: _random);
        }
      case < 66:
        // 歪头，过一会儿再回正。
        _motion.tiltTo(0.055 * (_random.nextBool() ? 1 : -1));
        _revertTimer?.cancel();
        _revertTimer = Timer(
          Duration(milliseconds: 1300 + _random.nextInt(1200)),
          () => _motion.tiltTo(0),
        );
      case < 81:
        _motion.littleBounce();
      case < 91:
        _motion.wave();
        _revertTimer?.cancel();
        _revertTimer = Timer(
          const Duration(milliseconds: 900),
          _motion.lowerArm,
        );
      default:
        // 深呼吸一下。
        _motion.sigh();
        _revertTimer?.cancel();
        _revertTimer = Timer(
          const Duration(milliseconds: 2200),
          _motion.breatheNormally,
        );
    }
  }

  void _handleTap() {
    HapticFeedback.lightImpact();
    _motion.tap();
    _happyTimer?.cancel();
    setState(() => _happy = true);
    _happyTimer = Timer(const Duration(milliseconds: 700), () {
      if (mounted) setState(() => _happy = false);
    });
    // 开心完把手臂放下来，不然会一直举着。
    _revertTimer?.cancel();
    _revertTimer = Timer(const Duration(milliseconds: 700), _motion.lowerArm);
    widget.onTap?.call();
  }

  @override
  Widget build(BuildContext context) {
    final XiaoqingMood effective =
        _happy || widget.mood == XiaoqingMood.happy
        ? XiaoqingMood.happy
        : widget.mood;
    return RepaintBoundary(
      child: GestureDetector(
        onTap: _handleTap,
        behavior: HitTestBehavior.opaque,
        child: CustomPaint(
          size: Size.square(widget.size),
          painter: _PepperPainter(
            motion: _motion,
            repaint: _frame,
            mood: effective,
          ),
        ),
      ),
    );
  }
}

/// 一条带阻尼的弹簧。动画全靠它，所以动作有惯性、会过冲，不像插值。
class _Spring {
  _Spring(
    double initial, {
    required this.stiffness,
    required this.damping,
  }) : value = initial,
       target = initial;

  double value;
  double target;
  double velocity = 0;
  final double stiffness;
  final double damping;

  void step(double dt) {
    // 两个子步，帧率抖动时也稳。
    final double h = dt / 2;
    for (int i = 0; i < 2; i++) {
      final double accel = (target - value) * stiffness - velocity * damping;
      velocity += accel * h;
      value += velocity * h;
    }
  }

  void kick(double v) {
    velocity += v;
  }
}

class _Motion {
  final _Spring gazeX = _Spring(0, stiffness: 330, damping: 26);
  final _Spring gazeY = _Spring(0, stiffness: 330, damping: 26);
  final _Spring tilt = _Spring(0, stiffness: 70, damping: 11);
  final _Spring squash = _Spring(1, stiffness: 320, damping: 20);
  final _Spring hop = _Spring(0, stiffness: 220, damping: 15);
  final _Spring arm = _Spring(0.55, stiffness: 130, damping: 14);
  final _Spring breathAmp = _Spring(1, stiffness: 16, damping: 7);

  double _time = 0;
  double _blinkT = -1;

  late final List<_Spring> _springs = <_Spring>[
    gazeX,
    gazeY,
    tilt,
    squash,
    hop,
    arm,
    breathAmp,
  ];

  bool get isBlinking => _blinkT >= 0;

  /// 两个不同周期的正弦叠加，合起来的循环长到几乎看不出来。
  double get breath {
    final double a =
        math.sin(_time * 2 * math.pi / 3.7) * 0.62 +
        math.sin(_time * 2 * math.pi / 6.1 + 1.3) * 0.38;
    return a * breathAmp.value;
  }

  /// 很慢的重心左右换。
  double get shift => math.sin(_time * 2 * math.pi / 9.7);

  /// 身体整体的轻微摇摆。
  double get sway => math.sin(_time * 2 * math.pi / 8.3 + 0.6);

  /// 0 睁开，1 完全闭上。
  double get blink {
    if (_blinkT < 0) return 0;
    return math.pow(math.sin(math.pi * _blinkT), 0.65).toDouble();
  }

  double get time => _time;

  void step(double dt) {
    _time += dt;
    if (_blinkT >= 0) {
      _blinkT += dt / 0.15;
      if (_blinkT > 1) _blinkT = -1;
    }
    for (final _Spring s in _springs) {
      s.step(dt);
    }
  }

  void lookAt(Offset target) {
    gazeX.target = target.dx.clamp(-1.0, 1.0);
    gazeY.target = target.dy.clamp(-1.0, 1.0);
  }

  void glance(Offset? target, {math.Random? random}) {
    final Offset spot;
    if (target != null) {
      spot = target;
    } else {
      const List<Offset> spots = <Offset>[
        Offset(-0.72, 0.08),
        Offset(0.72, 0.04),
        Offset(-0.28, -0.46),
        Offset(0.34, -0.38),
        Offset(0.06, 0.42),
        Offset(0, 0),
      ];
      final Offset base = spots[random!.nextInt(spots.length)];
      spot = Offset(
        base.dx + (random.nextDouble() - 0.5) * 0.18,
        base.dy + (random.nextDouble() - 0.5) * 0.18,
      );
    }
    gazeX.target = spot.dx.clamp(-1.0, 1.0);
    gazeY.target = spot.dy.clamp(-1.0, 1.0);
    tilt.target = spot.dx * 0.016;
  }

  void startBlink() {
    if (_blinkT < 0) _blinkT = 0;
  }

  void tiltTo(double value) => tilt.target = value;

  void tap() {
    squash.value = 0.8;
    squash.velocity = 0;
    hop.velocity = -250;
    arm.target = -0.55;
    startBlink();
  }

  void littleBounce() {
    squash.value = 0.93;
    hop.velocity = -120;
  }

  void wave() {
    arm.target = -0.5;
    tilt.target = 0.03;
  }

  void lowerArm() => arm.target = 0.55;

  void sigh() => breathAmp.target = 1.6;

  void breatheNormally() => breathAmp.target = 1;
}

class _PepperPainter extends CustomPainter {
  _PepperPainter({
    required this.motion,
    required this.mood,
    required Listenable repaint,
  }) : super(repaint: repaint);

  final _Motion motion;
  final XiaoqingMood mood;

  /// 全部按 200 x 200 的设计稿坐标画，最后整体缩放。
  static const double _design = 200;

  static const Color _ink = Color(0xFF25401F);
  static const Color _mouth = Color(0xFF33502F);
  static const Offset _bodyBottom = Offset(100, 180);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / _design);
    _paintScene(canvas);
    canvas.restore();
  }

  void _paintScene(Canvas canvas) {
    final double breath = motion.breath;
    final double breathX = 1 - 0.013 * breath;
    final double breathY = 1 + 0.022 * breath;

    final double sq = motion.squash.value.clamp(0.7, 1.15);
    final double sx = breathX * (1 + (1 - sq) * 0.9);
    final double sy = breathY * sq;

    final double hop = motion.hop.value;
    final double lift = (-hop / 26).clamp(0.0, 1.0);
    final double tilt = motion.tilt.value + motion.sway * 0.01;
    final double shift = motion.shift * 1.4;

    _paintShadow(canvas, sx: sx, lift: lift, shift: shift);

    if (mood == XiaoqingMood.thinking) {
      _paintThinkingDots(canvas, motion.time);
    }

    canvas.save();
    canvas.translate(shift, hop);
    canvas.translate(_bodyBottom.dx, _bodyBottom.dy);
    canvas.rotate(tilt);
    canvas.scale(sx, sy);
    canvas.translate(-_bodyBottom.dx, -_bodyBottom.dy);

    _paintFeet(canvas);
    _paintArms(canvas);
    _paintBody(canvas);
    _paintStem(canvas);
    _paintFace(canvas);
    canvas.restore();
  }

  void _paintShadow(
    Canvas canvas, {
    required double sx,
    required double lift,
    required double shift,
  }) {
    canvas.save();
    canvas.translate(100 + shift, 186 - lift * 4);
    canvas.scale(sx - lift * 0.2, 1 - lift * 0.28);

    // 两层：贴地的硬影 + 周围一圈软影。
    canvas.drawOval(
      Rect.fromCenter(center: Offset.zero, width: 108, height: 24),
      Paint()
        ..color = Color.fromRGBO(28, 54, 30, 0.07 - 0.02 * lift)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
    );
    canvas.drawOval(
      Rect.fromCenter(center: Offset.zero, width: 78, height: 13),
      Paint()..color = Color.fromRGBO(24, 48, 26, 0.18 - 0.07 * lift),
    );
    canvas.restore();
  }

  void _paintThinkingDots(Canvas canvas, double t) {
    for (int i = 0; i < 3; i++) {
      final double phase = (t * 1.5 - i * 0.16) % 1.0;
      final double bounce = math.sin(phase * math.pi * 2) * 3;
      final double alpha =
          0.28 + 0.5 * (0.5 + 0.5 * math.cos(phase * math.pi * 2));
      canvas.drawCircle(
        Offset(81 + i * 19, 17 + bounce),
        4.2,
        Paint()..color = Color.fromRGBO(70, 140, 66, alpha),
      );
    }
  }

  void _paintFeet(Canvas canvas) {
    for (final double x in <double>[78, 122]) {
      final Rect foot = Rect.fromCenter(
        center: Offset(x, 181),
        width: 26,
        height: 14,
      );
      canvas.drawOval(
        foot,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: <Color>[Color(0xFF63B65A), Color(0xFF3C8744)],
          ).createShader(foot),
      );
    }
  }

  void _paintArms(Canvas canvas) {
    switch (mood) {
      case XiaoqingMood.happy:
        _paintArm(canvas, right: false, angle: -0.78);
        _paintArm(canvas, right: true, angle: -0.78);
        break;
      case XiaoqingMood.thinking:
        _paintArm(canvas, right: false, angle: 0.45);
        _paintArmTo(canvas, const Offset(149, 126), const Offset(151, 139));
        break;
      case XiaoqingMood.reading:
        _paintArmTo(canvas, const Offset(51, 126), const Offset(78, 150));
        _paintArmTo(canvas, const Offset(149, 126), const Offset(122, 150));
        break;
      case XiaoqingMood.watching:
        _paintArm(canvas, right: false, angle: 0.42);
        _paintArmTo(canvas, const Offset(149, 126), const Offset(139, 97));
        break;
      case XiaoqingMood.coffee:
        _paintArm(canvas, right: false, angle: 0.35);
        _paintArmTo(canvas, const Offset(149, 126), const Offset(141, 143));
        break;
      case XiaoqingMood.music:
        _paintArm(canvas, right: false, angle: motion.arm.value * 0.6);
        _paintArm(canvas, right: true, angle: motion.arm.value * 0.6);
        break;
      case XiaoqingMood.typing:
        _paintArm(canvas, right: false, angle: 0.5);
        _paintArmTo(canvas, const Offset(149, 126), const Offset(158, 116));
        break;
      case XiaoqingMood.replying:
        _paintArm(canvas, right: false, angle: -0.45);
        _paintArmTo(canvas, const Offset(149, 126), const Offset(160, 118));
        break;
      case XiaoqingMood.idle:
        _paintArm(canvas, right: false, angle: motion.arm.value);
        _paintArm(canvas, right: true, angle: motion.arm.value);
        break;
    }
  }

  /// 从肩膀到指定点的一条手臂，用来拿东西。
  void _paintArmTo(Canvas canvas, Offset from, Offset to) {
    final Offset delta = to - from;
    final double length = delta.distance;
    canvas.save();
    canvas.translate(from.dx, from.dy);
    canvas.rotate(math.atan2(delta.dy, delta.dx));
    final Rect rect = Rect.fromLTWH(-4, -6, length + 8, 12);
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(6)),
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[Color(0xFF7CD466), Color(0xFF4EA845)],
        ).createShader(rect),
    );
    canvas.restore();
  }

  void _paintHand(Canvas canvas, Offset at) {
    canvas.drawCircle(at, 8, Paint()..color = const Color(0xFF6FCB55));
    canvas.drawCircle(
      at + const Offset(-2, -2.5),
      2.6,
      Paint()..color = const Color(0x40FFFFFF),
    );
  }

  void _paintArm(Canvas canvas, {required bool right, required double angle}) {
    canvas.save();
    canvas.translate(right ? 149 : 51, 126);
    canvas.rotate(right ? -angle : angle);
    if (!right) canvas.scale(-1, 1);

    // 肩部的一点阴影，让手臂像是从身体里长出来的。
    canvas.drawCircle(
      const Offset(0, 0),
      8,
      Paint()..color = const Color(0x1A1F5B2A),
    );

    final Rect arm = const Rect.fromLTWH(0, -6, 26, 12);
    canvas.drawRRect(
      RRect.fromRectAndRadius(arm, const Radius.circular(6)),
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[Color(0xFF7CD466), Color(0xFF4EA845)],
        ).createShader(arm),
    );
    canvas.restore();
  }

  void _paintBody(Canvas canvas) {
    // 椒肩 + 中间凹口，别画成鸡蛋。
    final Path body = Path()
      ..moveTo(100, 178)
      ..cubicTo(65, 178, 45, 154, 44, 126)
      ..cubicTo(43, 100, 51, 76, 66, 60)
      ..cubicTo(76, 51, 89, 54, 100, 78)
      ..cubicTo(111, 54, 124, 51, 134, 60)
      ..cubicTo(149, 76, 157, 100, 156, 126)
      ..cubicTo(155, 154, 135, 178, 100, 178)
      ..close();

    final Rect bounds = const Rect.fromLTWH(43, 50, 114, 128);
    canvas.drawPath(
      body,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[
            Color(0xFFF2FFB4),
            Color(0xFFA8E966),
            Color(0xFF57AD52),
            Color(0xFF2F7D3D),
          ],
          stops: <double>[0, 0.34, 0.72, 1],
        ).createShader(bounds),
    );

    canvas.save();
    canvas.clipPath(body);

    // 底部环境阴影：球体的接触感。
    canvas.drawOval(
      Rect.fromCenter(center: const Offset(102, 190), width: 150, height: 90),
      Paint()
        ..shader = const RadialGradient(
          colors: <Color>[Color(0x38143C1C), Color(0x00143C1C)],
        ).createShader(
          Rect.fromCenter(
            center: const Offset(102, 190),
            width: 150,
            height: 90,
          ),
        ),
    );

    // 左上高光。
    canvas.save();
    canvas.translate(74, 84);
    canvas.rotate(-0.5);
    canvas.drawOval(
      Rect.fromCenter(center: Offset.zero, width: 30, height: 64),
      Paint()
        ..shader = const RadialGradient(
          colors: <Color>[Color(0x66FFFFFF), Color(0x00FFFFFF)],
        ).createShader(
          Rect.fromCenter(center: Offset.zero, width: 30, height: 64),
        ),
    );
    canvas.restore();

    // 几颗小雀斑，破一点“矢量感”。
    for (final Offset p in const <Offset>[
      Offset(131, 117),
      Offset(136, 124),
      Offset(127, 128),
    ]) {
      canvas.drawCircle(p, 1.5, Paint()..color = const Color(0x1F235F2B));
    }

    // 右下一条很淡的瓣缝，暗示青椒的棱。
    canvas.drawPath(
      Path()
        ..moveTo(137, 96)
        ..cubicTo(143, 122, 138, 150, 124, 166),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round
        ..color = const Color(0x222E6B34),
    );

    canvas.restore();

    // 轮廓线带一点由深到浅的变化。
    canvas.drawPath(
      body,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[Color(0x40396B35), Color(0x2B245128)],
        ).createShader(bounds),
    );
  }

  void _paintStem(Canvas canvas) {
    // 蒂根部的凹窝阴影。
    canvas.drawOval(
      Rect.fromCenter(center: const Offset(100, 76), width: 34, height: 12),
      Paint()..color = const Color(0x2E1E4A22),
    );

    final Path stem = Path()
      ..moveTo(94, 78)
      ..cubicTo(97, 60, 101, 46, 109, 33)
      ..cubicTo(114, 46, 111, 62, 106, 79)
      ..close();

    final Rect stemBounds = const Rect.fromLTWH(92, 31, 24, 50);
    canvas.drawPath(
      stem,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[Color(0xFF7FC65A), Color(0xFF3F8238)],
        ).createShader(stemBounds),
    );
    canvas.drawPath(
      stem,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..color = const Color(0x4D2F6B33),
    );
    canvas.drawPath(
      Path()
        ..moveTo(99, 70)
        ..cubicTo(101, 56, 104, 46, 108, 38),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xB3B6E886),
    );
  }

  void _paintFace(Canvas canvas) {
    // 头微微跟着视线偏一点。
    canvas.save();
    canvas.translate(100, 116);
    canvas.rotate(motion.gazeX.value * 0.028);
    canvas.translate(-100, -116);

    _paintEyes(canvas);
    _paintCheeks(canvas);
    _paintMouth(canvas);
    _paintProps(canvas);

    canvas.restore();
  }

  void _paintEyes(Canvas canvas) {
    const List<Offset> eyes = <Offset>[Offset(79, 108), Offset(121, 108)];
    final double blink = motion.blink;

    if (mood == XiaoqingMood.happy || mood == XiaoqingMood.music) {
      for (final Offset e in eyes) {
        canvas.drawPath(
          Path()
            ..moveTo(e.dx - 11, e.dy + 3)
            ..quadraticBezierTo(e.dx, e.dy - 10, e.dx + 11, e.dy + 3),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 4
            ..strokeCap = StrokeCap.round
            ..color = _ink,
        );
      }
      return;
    }

    final bool closed = blink > 0.82;
    final Offset g = switch (mood) {
      XiaoqingMood.thinking => const Offset(0.55, -0.12),
      XiaoqingMood.reading => const Offset(0.0, 0.85),
      XiaoqingMood.watching => const Offset(0.55, -0.45),
      XiaoqingMood.coffee => const Offset(0.3, 0.45),
      XiaoqingMood.typing => const Offset(0.3, 0.72),
      XiaoqingMood.replying => const Offset(0.12, -0.04),
      XiaoqingMood.idle ||
      XiaoqingMood.happy ||
      XiaoqingMood.music => Offset(
        motion.gazeX.value,
        motion.gazeY.value,
      ),
    };
    final Offset shift = Offset(
      g.dx.clamp(-1.0, 1.0) * 5.6,
      g.dy.clamp(-1.0, 1.0) * 4.9,
    );

    for (final Offset e in eyes) {
      if (closed) {
        canvas.drawPath(
          Path()
            ..moveTo(e.dx - 10, e.dy + 1)
            ..quadraticBezierTo(e.dx, e.dy + 8, e.dx + 10, e.dy + 1),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3.4
            ..strokeCap = StrokeCap.round
            ..color = _ink,
        );
        continue;
      }

      final double open = 1 - blink;
      final Rect eyeRect = Rect.fromCenter(
        center: e,
        width: 31,
        height: 36 * open,
      );

      // 眼白也不是纯白，下缘偏暖。
      canvas.drawOval(
        eyeRect,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: <Color>[Color(0xFFFFFFFF), Color(0xFFF0F5E4)],
          ).createShader(eyeRect),
      );

      final Path clip = Path()..addOval(eyeRect);
      canvas.save();
      canvas.clipPath(clip);

      // 上眼皮的阴影。
      canvas.drawRect(
        Rect.fromLTWH(
          eyeRect.left,
          eyeRect.top,
          eyeRect.width,
          eyeRect.height * 0.34,
        ),
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: <Color>[Color(0x1F33502F), Color(0x0033502F)],
          ).createShader(eyeRect),
      );

      final Offset pupil = e + Offset(shift.dx, shift.dy * open);
      final Rect iris = Rect.fromCircle(center: pupil, radius: 8.6);
      canvas.drawCircle(
        pupil,
        8.6,
        Paint()
          ..shader = const RadialGradient(
            colors: <Color>[Color(0xFF1A2C18), Color(0xFF3E5C34)],
            stops: <double>[0.55, 1],
          ).createShader(iris),
      );
      // 瞳仁。
      canvas.drawCircle(pupil, 4.1, Paint()..color = const Color(0xFF15240F));

      // 两个高光：大的偏柔，小的更亮。
      canvas.drawCircle(
        pupil + const Offset(-2.5, -2.8),
        2.9,
        Paint()..color = const Color(0xF2FFFFFF),
      );
      canvas.drawCircle(
        pupil + const Offset(2.9, 2.1),
        1.1,
        Paint()..color = const Color(0x8CFFFFFF),
      );
      canvas.restore();

      // 下眼睑一点点阴影。
      canvas.drawPath(
        Path()
          ..moveTo(e.dx - 10, e.dy + 13 * open)
          ..quadraticBezierTo(e.dx, e.dy + 16 * open, e.dx + 10, e.dy + 13 * open),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4
          ..color = const Color(0x1F33502F),
      );
    }
  }

  void _paintCheeks(Canvas canvas) {
    for (final double x in <double>[63, 137]) {
      final Rect r = Rect.fromCircle(center: Offset(x, 134), radius: 12);
      canvas.drawCircle(
        Offset(x, 134),
        12,
        Paint()
          ..shader = RadialGradient(
            colors: const <Color>[Color(0x5CFF8578), Color(0x1FFF8578), Color(0x00FF8578)],
            stops: const <double>[0, 0.55, 1],
          ).createShader(r),
      );
    }
  }

  void _paintMouth(Canvas canvas) {
    const Offset mouth = Offset(100, 136);

    if (mood == XiaoqingMood.happy) {
      final Path m = Path()
        ..moveTo(mouth.dx - 10.5, mouth.dy - 1)
        ..quadraticBezierTo(mouth.dx - 1, mouth.dy + 14, mouth.dx + 10, mouth.dy - 1.5)
        ..quadraticBezierTo(mouth.dx + 1, mouth.dy + 2.5, mouth.dx - 10.5, mouth.dy - 1)
        ..close();
      canvas.drawPath(
        m,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: <Color>[Color(0xFF3B5A36), Color(0xFF233A22)],
          ).createShader(
            Rect.fromCenter(center: mouth, width: 24, height: 18),
          ),
      );
      canvas.save();
      canvas.clipPath(m);
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(mouth.dx, mouth.dy + 11),
          width: 13,
          height: 8,
        ),
        Paint()
          ..shader = const RadialGradient(
            colors: <Color>[Color(0xFFFFA09A), Color(0xFFE07A76)],
          ).createShader(
            Rect.fromCircle(center: Offset(mouth.dx, mouth.dy + 11), radius: 7),
          ),
      );
      canvas.restore();
      return;
    }

    if (mood == XiaoqingMood.thinking ||
        mood == XiaoqingMood.watching ||
        mood == XiaoqingMood.coffee) {
      final Rect o = Rect.fromCenter(
        center: mouth + const Offset(0, 2),
        width: 7,
        height: 8,
      );
      canvas.drawOval(o, Paint()..color = _mouth);
      canvas.drawOval(
        o,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = const Color(0x331C2E1A),
      );
      return;
    }

    // 输出时嘴巴一张一合。
    if (mood == XiaoqingMood.replying) {
      final double open = 0.65 + 0.35 * math.sin(motion.time * 7);
      final Rect talk = Rect.fromCenter(
        center: mouth + const Offset(0, 3),
        width: 12,
        height: 11 * open,
      );
      canvas.drawOval(talk, Paint()..color = _mouth);
      canvas.save();
      canvas.clipPath(Path()..addOval(talk));
      canvas.drawOval(
        Rect.fromCenter(
          center: mouth + const Offset(0, 6.5),
          width: 8,
          height: 5,
        ),
        Paint()..color = const Color(0xFFE58E88),
      );
      canvas.restore();
      return;
    }

    // 稍微不对称的笑，比正圆弧自然。
    final Path smile = Path()
      ..moveTo(mouth.dx - 8.5, mouth.dy + 0.5)
      ..quadraticBezierTo(mouth.dx - 0.5, mouth.dy + 8.5, mouth.dx + 8, mouth.dy - 0.5);
    canvas.drawPath(
      smile,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round
        ..color = _mouth,
    );
    // 嘴角的小小加深。
    canvas.drawCircle(
      Offset(mouth.dx + 8, mouth.dy - 0.5),
      1.1,
      Paint()..color = const Color(0x55234020),
    );
  }

  void _paintProps(Canvas canvas) {
    final double t = motion.time;
    switch (mood) {
      case XiaoqingMood.thinking:
        _paintMagnifier(canvas, t);
        _paintHand(canvas, const Offset(151, 139));
        break;
      case XiaoqingMood.reading:
        _paintBook(canvas, t);
        _paintHand(canvas, const Offset(78, 150));
        _paintHand(canvas, const Offset(122, 150));
        break;
      case XiaoqingMood.watching:
        _paintTelescope(canvas, t);
        _paintHand(canvas, const Offset(139, 97));
        break;
      case XiaoqingMood.coffee:
        _paintCoffee(canvas, t);
        _paintHand(canvas, const Offset(141, 143));
        break;
      case XiaoqingMood.music:
        _paintHeadphones(canvas, t);
        break;
      case XiaoqingMood.typing:
        _paintPencil(canvas, t);
        _paintHand(canvas, const Offset(158, 116));
        break;
      case XiaoqingMood.replying:
        _paintSpeechBubble(canvas, t);
        _paintHand(canvas, const Offset(160, 118));
        break;
      case XiaoqingMood.idle:
      case XiaoqingMood.happy:
        break;
    }
  }

  /// 举在右眼前面的放大镜。
  void _paintMagnifier(Canvas canvas, double t) {
    const Offset center = Offset(122, 108);
    const double r = 25;
    canvas.drawCircle(center, r, Paint()..color = const Color(0x2E9ADCFF));
    canvas.drawCircle(
      center,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5.5
        ..color = const Color(0xFF3D5A57),
    );
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: r - 4),
      -2.5,
      0.9,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4
        ..strokeCap = StrokeCap.round
        ..color = const Color(0x99FFFFFF),
    );

    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(math.sin(t * 2.2) * 0.02);
    const Offset from = Offset(17.7, 17.7);
    const Offset to = Offset(29, 31);
    canvas.drawLine(
      from,
      to,
      Paint()
        ..strokeWidth = 9
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xFF7A563E),
    );
    canvas.drawLine(
      from,
      from + const Offset(5, 5),
      Paint()
        ..strokeWidth = 9
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xFF3D5A57),
    );
    canvas.restore();
  }

  /// 待机时捧着一本书看。
  void _paintBook(Canvas canvas, double t) {
    final double bob = math.sin(t * 1.5) * 1.1;
    canvas.save();
    canvas.translate(100, 162 + bob);
    canvas.rotate(-0.05);

    final Paint cover = Paint()..color = const Color(0xFF3F8B4A);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(-35, -18, 34, 36),
        const Radius.circular(3),
      ),
      cover,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(1, -18, 34, 36),
        const Radius.circular(3),
      ),
      cover,
    );

    final Paint paper = Paint()..color = const Color(0xFFFFFBEC);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(-32, -15, 31, 30),
        const Radius.circular(2),
      ),
      paper,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(1, -15, 31, 30),
        const Radius.circular(2),
      ),
      paper,
    );

    final Paint line = Paint()
      ..color = const Color(0x3833502F)
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round;
    for (int i = 0; i < 3; i++) {
      final double y = -8.0 + i * 7;
      canvas.drawLine(Offset(-27, y), Offset(-6, y), line);
      canvas.drawLine(Offset(6, y), Offset(27, y), line);
    }
    canvas.drawLine(
      const Offset(0, -17),
      const Offset(0, 17),
      Paint()
        ..color = const Color(0x5533502F)
        ..strokeWidth = 2,
    );
    canvas.restore();
  }

  /// 待机时举着望远镜看远处。
  void _paintTelescope(Canvas canvas, double t) {
    canvas.save();
    canvas.translate(122, 106);
    canvas.rotate(-0.52 + math.sin(t * 1.3) * 0.02);

    final Rect tube = const Rect.fromLTWH(0, -8, 44, 16);
    canvas.drawRRect(
      RRect.fromRectAndRadius(tube, const Radius.circular(6)),
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[Color(0xFF76BEDC), Color(0xFF2F6F8F)],
        ).createShader(tube),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(38, -10, 9, 20),
        const Radius.circular(3),
      ),
      Paint()..color = const Color(0xFF27505F),
    );
    canvas.drawOval(
      const Rect.fromLTWH(43, -9, 7, 18),
      Paint()..color = const Color(0xCCD8F3FB),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(-3, -6, 9, 12),
        const Radius.circular(3),
      ),
      Paint()..color = const Color(0xFF27505F),
    );
    canvas.restore();
  }

  /// 捧着一杯热咖啡。
  void _paintCoffee(Canvas canvas, double t) {
    final double steam = math.sin(t * 1.8) * 1.6;

    final Rect cup = const Rect.fromLTWH(126, 136, 26, 24);
    canvas.drawRRect(
      RRect.fromRectAndRadius(cup, const Radius.circular(5)),
      Paint()..color = const Color(0xFFF4F1E8),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(128, 138, 22, 6),
        const Radius.circular(3),
      ),
      Paint()..color = const Color(0xFF6B4430),
    );
    canvas.drawArc(
      Rect.fromCircle(center: const Offset(153, 147), radius: 7),
      -1.4,
      2.4,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..color = const Color(0xFFE8E2D4),
    );
    final Paint steamPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round
      ..color = const Color(0x99FFFFFF);
    for (int i = 0; i < 2; i++) {
      final double x = 133 + i * 9;
      canvas.drawPath(
        Path()
          ..moveTo(x, 134)
          ..cubicTo(
            x - 5 + steam,
            126,
            x + 5 - steam,
            119,
            x,
            111,
          ),
        steamPaint,
      );
    }
  }

  /// 戴着耳机听歌，头顶飘两个音符。
  void _paintHeadphones(Canvas canvas, double t) {
    const Color shell = Color(0xFF3B4652);
    canvas.drawArc(
      const Rect.fromLTRB(44, 52, 156, 150),
      math.pi,
      math.pi,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 7
        ..strokeCap = StrokeCap.round
        ..color = shell,
    );
    for (final double x in <double>[46, 154]) {
      final Rect cup = Rect.fromCenter(
        center: Offset(x, 118),
        width: 22,
        height: 30,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(cup, const Radius.circular(8)),
        Paint()..color = shell,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(x, 118), width: 14, height: 22),
          const Radius.circular(6),
        ),
        Paint()..color = const Color(0xFF6E7C8C),
      );
    }

    _paintMusicNote(canvas, Offset(70, 48 + math.sin(t * 2) * 2));
    _paintMusicNote(canvas, Offset(130, 38 + math.cos(t * 2.3) * 2));
  }

  void _paintMusicNote(Canvas canvas, Offset at) {
    final Color ink = const Color(0xFF3B4652);
    canvas.drawOval(
      Rect.fromCenter(center: at, width: 9, height: 6.5),
      Paint()..color = ink,
    );
    final Paint stroke = Paint()
      ..color = ink
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      at + const Offset(4, 0),
      at + const Offset(4, -16),
      stroke,
    );
    canvas.drawLine(
      at + const Offset(4, -16),
      at + const Offset(10, -12),
      stroke,
    );
  }

  /// 你打字时它在旁边记笔记。
  void _paintPencil(Canvas canvas, double t) {
    final double wiggle = math.sin(t * 7.5) * 0.05;
    canvas.save();
    canvas.translate(158, 112);
    canvas.rotate(0.6 + wiggle);
    canvas.drawRect(
      const Rect.fromLTWH(-4.5, -26, 9, 44),
      Paint()..color = const Color(0xFFF6C445),
    );
    canvas.drawRect(
      const Rect.fromLTWH(-4.5, 12, 9, 5),
      Paint()..color = const Color(0xFFE0AC36),
    );
    canvas.drawPath(
      Path()
        ..moveTo(-4.5, 18)
        ..lineTo(4.5, 18)
        ..lineTo(0, 30)
        ..close(),
      Paint()..color = const Color(0xFFE9D9AC),
    );
    canvas.drawPath(
      Path()
        ..moveTo(-1.7, 25)
        ..lineTo(1.7, 25)
        ..lineTo(0, 30)
        ..close(),
      Paint()..color = const Color(0xFF3A3A34),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(-4.5, -31, 9, 7),
        const Radius.circular(2),
      ),
      Paint()..color = const Color(0xFFF09A9A),
    );
    canvas.drawRect(
      const Rect.fromLTWH(-4.5, -24, 9, 3),
      Paint()..color = const Color(0xFF9AA0A6),
    );
    final Paint motionLine = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round
      ..color = const Color(0x4033502F);
    canvas.drawLine(const Offset(8, 4), const Offset(15, 4), motionLine);
    canvas.drawLine(const Offset(8, 10), const Offset(13, 10), motionLine);
    canvas.restore();
  }

  /// 输出时的对话气泡。
  void _paintSpeechBubble(Canvas canvas, double t) {
    final double bob = math.sin(t * 2.8) * 1.4;
    canvas.save();
    canvas.translate(0, bob);
    final Rect rect = const Rect.fromLTWH(116, 34, 58, 38);
    final Path bubble = Path()
      ..addRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(12)),
      )
      ..moveTo(132, 71)
      ..lineTo(121, 85)
      ..lineTo(144, 72)
      ..close();
    canvas.drawPath(bubble, Paint()..color = const Color(0xFFFFFDF4));
    canvas.drawPath(
      bubble,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = const Color(0x332E6B34),
    );
    for (int i = 0; i < 3; i++) {
      final double phase = (t * 2.2 - i * 0.18) % 1.0;
      final double dy = math.sin(phase * math.pi * 2) * 2.2;
      canvas.drawCircle(
        Offset(132 + i * 13, 54 + dy),
        3.6,
        Paint()..color = const Color(0xFF4FA84D),
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _PepperPainter oldDelegate) =>
      oldDelegate.mood != mood;
}
