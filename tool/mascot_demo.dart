import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import 'package:qingjiaowei/widgets/xiaoqing_mascot.dart';

/// 小青形象 Demo。
///
/// 独立入口，和正式 App 完全不连通：
///   flutter run -t tool/mascot_demo.dart
/// 看顺眼之后再决定放进首页入口条 / 聊天页。
void main() => runApp(const _DemoApp());

class _DemoApp extends StatefulWidget {
  const _DemoApp();

  @override
  State<_DemoApp> createState() => _DemoAppState();
}

class _DemoAppState extends State<_DemoApp> {
  bool _dark = false;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '小青形象 Demo',
      debugShowCheckedModeBanner: false,
      themeMode: _dark ? ThemeMode.dark : ThemeMode.light,
      theme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: const Color(0xFF4FA83D),
        scaffoldBackgroundColor: const Color(0xFFF5F8F0),
      ),
      darkTheme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: const Color(0xFF4FA83D),
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF10150F),
      ),
      home: _DemoPage(
        dark: _dark,
        onToggleDark: () => setState(() => _dark = !_dark),
      ),
    );
  }
}

class _DemoPage extends StatefulWidget {
  const _DemoPage({required this.dark, required this.onToggleDark});

  final bool dark;
  final VoidCallback onToggleDark;

  @override
  State<_DemoPage> createState() => _DemoPageState();
}

class _DemoPageState extends State<_DemoPage> {
  final GlobalKey _stageKey = GlobalKey();
  XiaoqingMood _mood = XiaoqingMood.idle;
  Offset _look = Offset.zero;

  @override
  void initState() {
    super.initState();
    // 方便截状态图：?mood=thinking / ?gaze=0.8,-0.4
    final Map<String, String> q = Uri.base.queryParameters;
    switch (q['mood']) {
      case 'thinking':
        _mood = XiaoqingMood.thinking;
      case 'happy':
        _mood = XiaoqingMood.happy;
      case 'typing':
        _mood = XiaoqingMood.typing;
      case 'replying':
        _mood = XiaoqingMood.replying;
    }
    final List<String> gaze = (q['gaze'] ?? '').split(',');
    if (gaze.length == 2) {
      _look = Offset(
        (double.tryParse(gaze[0]) ?? 0).clamp(-1.0, 1.0),
        (double.tryParse(gaze[1]) ?? 0).clamp(-1.0, 1.0),
      );
    }
  }

  void _aim(Offset globalPosition) {
    final RenderBox? box =
        _stageKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null) return;
    final Offset local = box.globalToLocal(globalPosition);
    final Offset center = Offset(box.size.width / 2, box.size.height / 2);
    final Offset delta = local - center;
    setState(() {
      _look = Offset(
        (delta.dx / 130).clamp(-1.0, 1.0),
        (delta.dy / 130).clamp(-1.0, 1.0),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 40),
          children: <Widget>[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        '小青 · 形象 Demo',
                        style: Theme.of(context).textTheme.headlineSmall
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '移动鼠标（或手指），它会看着你；点一下，它会跳一下。',
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: Theme.of(
                            context,
                          ).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: widget.onToggleDark,
                  tooltip: '切换深浅色',
                  icon: Icon(
                    widget.dark
                        ? Icons.light_mode_outlined
                        : Icons.dark_mode_outlined,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Listener(
              onPointerDown: (PointerDownEvent e) => _aim(e.position),
              onPointerMove: (PointerMoveEvent e) => _aim(e.position),
              child: MouseRegion(
                onHover: (PointerHoverEvent e) => _aim(e.position),
                child: Container(
                  key: _stageKey,
                  height: 330,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(28),
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: isDark
                          ? const <Color>[
                              Color(0xFF1B2A18),
                              Color(0xFF0E130D),
                            ]
                          : const <Color>[
                              Color(0xFFEAF7DC),
                              Color(0xFFD3EDC2),
                            ],
                    ),
                    border: Border.all(
                      color: isDark
                          ? const Color(0x1FFFFFFF)
                          : const Color(0x14000000),
                    ),
                  ),
                  child: Center(
                    child: XiaoqingMascot(
                      size: 240,
                      mood: _mood,
                      lookAt: _look,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Center(
              child: SegmentedButton<XiaoqingMood>(
                showSelectedIcon: false,
                segments: const <ButtonSegment<XiaoqingMood>>[
                  ButtonSegment<XiaoqingMood>(
                    value: XiaoqingMood.idle,
                    label: Text('待机'),
                  ),
                  ButtonSegment<XiaoqingMood>(
                    value: XiaoqingMood.thinking,
                    label: Text('思考'),
                  ),
                  ButtonSegment<XiaoqingMood>(
                    value: XiaoqingMood.happy,
                    label: Text('开心'),
                  ),
                ],
                selected: <XiaoqingMood>{_mood},
                onSelectionChanged: (Set<XiaoqingMood> value) {
                  setState(() => _mood = value.first);
                },
              ),
            ),
            const SizedBox(height: 28),
            Text(
              '放进入口条后大概是这样',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(24),
                color: isDark
                    ? const Color(0xFF1E241B)
                    : const Color(0xFFFFFFFF),
                border: Border.all(
                  color: isDark
                      ? const Color(0x1FFFFFFF)
                      : const Color(0x14000000),
                ),
              ),
              child: Row(
                children: <Widget>[
                  XiaoqingMascot(
                    size: 46,
                    mood: _mood,
                    lookAt: _look,
                    animate: false,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      '问我：下次聚会在哪？',
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: Theme.of(
                          context,
                        ).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  Text(
                    '小青',
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      color: const Color(0xFF3F8F3A),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: <Widget>[
                _SizeSample(
                  size: 56,
                  mood: _mood,
                  look: _look,
                  label: '56',
                ),
                const SizedBox(width: 20),
                _SizeSample(
                  size: 40,
                  mood: _mood,
                  look: _look,
                  label: '40',
                ),
                const SizedBox(width: 20),
                _SizeSample(
                  size: 28,
                  mood: _mood,
                  look: _look,
                  label: '28',
                ),
                const Spacer(),
                Text(
                  '真实尺寸',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 28),
            Text(
              '说明：形象是代码画的，没有任何图片素材；动画只重绘它自己这一小块，'
              '不参与页面布局。',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                height: 1.5,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SizeSample extends StatelessWidget {
  const _SizeSample({
    required this.size,
    required this.mood,
    required this.look,
    required this.label,
  });

  final double size;
  final XiaoqingMood mood;
  final Offset look;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: <Widget>[
        XiaoqingMascot(
          size: size,
          mood: mood,
          lookAt: look,
          animate: false,
        ),
        const SizedBox(height: 6),
        Text(label, style: Theme.of(context).textTheme.labelSmall),
      ],
    );
  }
}
