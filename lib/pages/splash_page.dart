import 'package:flutter/material.dart';

import '../data/app_language.dart';
import '../theme/app_theme.dart';

/// 启动页：深色底 + 品牌绿光晕 + Logo 渐入。
/// 只做一次入场动画，不循环，避免一直占着画面。
class SplashPage extends StatefulWidget {
  const SplashPage({super.key});

  @override
  State<SplashPage> createState() => _SplashPageState();
}

class _SplashPageState extends State<SplashPage>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  )..forward();

  late final Animation<double> _logoIn = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0, 0.5, curve: Curves.easeOutCubic),
  );

  late final Animation<double> _ring = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0.15, 0.85, curve: Curves.easeOutCubic),
  );

  late final Animation<double> _titleIn = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0.25, 0.72, curve: Curves.easeOutCubic),
  );

  late final Animation<double> _tailIn = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0.45, 1, curve: Curves.easeOutCubic),
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.colors.background,
      body: Stack(
        children: <Widget>[
          const Positioned.fill(child: _Backdrop()),
          Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                SizedBox(
                  width: 190,
                  height: 190,
                  child: Stack(
                    alignment: Alignment.center,
                    children: <Widget>[
                      // 从 Logo 后面扩散出去的一圈绿光
                      FadeTransition(
                        opacity: _ring.drive(
                          Tween<double>(
                            begin: 0,
                            end: 1,
                          ).chain(CurveTween(curve: const Interval(0.55, 1))),
                        ),
                        child: ScaleTransition(
                          scale: _ring.drive(
                            Tween<double>(begin: 0.62, end: 1.35),
                          ),
                          child: Container(
                            width: 150,
                            height: 150,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: context.colors.accent.withValues(
                                  alpha: 0.22,
                                ),
                                width: 1.2,
                              ),
                            ),
                          ),
                        ),
                      ),
                      FadeTransition(
                        opacity: _logoIn,
                        child: ScaleTransition(
                          scale: _logoIn.drive(
                            Tween<double>(begin: 0.84, end: 1),
                          ),
                          child: const _Logo(),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 26),
                FadeTransition(
                  opacity: _titleIn,
                  child: SlideTransition(
                    position: _titleIn.drive(
                      Tween<Offset>(
                        begin: const Offset(0, 0.35),
                        end: Offset.zero,
                      ),
                    ),
                    child: Text(
                      tr('青椒味', 'QJW'),
                      style: TextStyle(
                        fontSize: 30,
                        height: 1.1,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 4,
                        color: context.colors.textPrimary,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                FadeTransition(
                  opacity: _tailIn,
                  child: Text(
                    tr('小组内容 · 聚会 · 读经'),
                    style: TextStyle(
                      fontSize: 12.5,
                      letterSpacing: 1.6,
                      color: context.colors.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 56,
            child: FadeTransition(
              opacity: _tailIn,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 1.8,
                      color: context.colors.accent,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    tr('正在准备…'),
                    style: TextStyle(
                      fontSize: 11.5,
                      letterSpacing: 1.2,
                      color: context.colors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 品牌 Logo：圆角、细描边、绿色柔光。
class _Logo extends StatelessWidget {
  const _Logo();

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: context.colors.accent.withValues(alpha: 0.30),
            blurRadius: 46,
            spreadRadius: 2,
          ),
          BoxShadow(
            color: Colors.black.withValues(
              alpha: context.colors.brightness == Brightness.dark ? 0.45 : 0.12,
            ),
            blurRadius: 18,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: Stack(
          children: <Widget>[
            Image.asset(
              'assets/logo.webp',
              width: 116,
              height: 116,
              fit: BoxFit.cover,
            ),
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(28),
                  border: Border.all(color: const Color(0x33FFFFFF)),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 背景：近黑底 + 顶部一点冷色、底部一团品牌绿。
class _Backdrop extends StatelessWidget {
  const _Backdrop();

  @override
  Widget build(BuildContext context) {
    final bool isDark = context.colors.brightness == Brightness.dark;
    final List<Color> background = isDark
        ? const <Color>[Color(0xFF0B0B0D), Color(0xFF0D1410), Color(0xFF07080A)]
        : <Color>[
            context.colors.background,
            Color.lerp(context.colors.background, context.colors.accent, 0.05)!,
            context.colors.bar,
          ];
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: background,
        ),
      ),
      child: Stack(
        children: <Widget>[
          Positioned(
            left: -120,
            right: -120,
            top: 120,
            child: Container(
              height: 420,
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  colors: <Color>[
                    context.colors.accent.withValues(alpha: 0.16),
                    Colors.transparent,
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            left: -80,
            right: -80,
            bottom: -160,
            child: Container(
              height: 380,
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  colors: <Color>[
                    context.colors.accent.withValues(
                      alpha: isDark ? 0.22 : 0.10,
                    ),
                    Colors.transparent,
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
