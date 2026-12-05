import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';

/// 青椒味的配色。
///
/// 深色是原来的近黑底 + 绿色点缀；浅色是白天用的米白底 + 深一点的绿，
/// 两套都挂在 ThemeData 的扩展里，页面统一用 `context.colors` 取色，
/// 这样跟随系统切换时不会出现「只换了一半」的黑卡片。
@immutable
class AppColors extends ThemeExtension<AppColors> {
  const AppColors({
    required this.brightness,
    required this.background,
    required this.bar,
    required this.surface,
    required this.surfaceHigh,
    required this.accent,
    required this.onAccent,
    required this.textPrimary,
    required this.textSecondary,
    required this.divider,
    required this.hairline,
    required this.info,
    required this.warning,
    required this.danger,
    required this.success,
  });

  final Brightness brightness;
  final Color background;
  final Color bar;
  final Color surface;
  final Color surfaceHigh;
  final Color accent;
  final Color onAccent;
  final Color textPrimary;
  final Color textSecondary;
  final Color divider;

  /// 图卡上的细描边。
  final Color hairline;

  /// 状态色：深色主题用亮色，浅色主题用深色，保证在卡片上看得清。
  final Color info;
  final Color warning;
  final Color danger;
  final Color success;

  static const AppColors dark = AppColors(
    brightness: Brightness.dark,
    background: Color(0xFF0B0B0D),
    bar: Color(0xFF0F0F12),
    surface: Color(0xFF17171A),
    surfaceHigh: Color(0xFF232328),
    accent: Color(0xFF7ACB4B),
    onAccent: Color(0xFF0A1607),
    textPrimary: Color(0xFFF5F5F7),
    textSecondary: Color(0xFF9A9AA2),
    divider: Color(0xFF2A2A2F),
    hairline: Color(0x2EFFFFFF),
    info: Color(0xFF8FB8FF),
    warning: Color(0xFFFFC96B),
    danger: Color(0xFFFF9B9B),
    success: Color(0xFF7ACB4B),
  );

  static const AppColors light = AppColors(
    brightness: Brightness.light,
    background: Color(0xFFF4F6F1),
    bar: Color(0xFFFFFFFF),
    surface: Color(0xFFFFFFFF),
    surfaceHigh: Color(0xFFE9EDE4),
    accent: Color(0xFF3F7A22),
    onAccent: Color(0xFFFFFFFF),
    textPrimary: Color(0xFF171A15),
    textSecondary: Color(0xFF646B60),
    divider: Color(0xFFDDE2D7),
    hairline: Color(0x1F000000),
    info: Color(0xFF2E6BB8),
    warning: Color(0xFF8A5A00),
    danger: Color(0xFFB3261E),
    success: Color(0xFF3F7A22),
  );

  static AppColors forBrightness(Brightness brightness) =>
      brightness == Brightness.dark ? dark : light;

  static AppColors of(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return theme.extension<AppColors>() ?? forBrightness(theme.brightness);
  }

  @override
  AppColors copyWith({
    Brightness? brightness,
    Color? background,
    Color? bar,
    Color? surface,
    Color? surfaceHigh,
    Color? accent,
    Color? onAccent,
    Color? textPrimary,
    Color? textSecondary,
    Color? divider,
    Color? hairline,
    Color? info,
    Color? warning,
    Color? danger,
    Color? success,
  }) {
    return AppColors(
      brightness: brightness ?? this.brightness,
      background: background ?? this.background,
      bar: bar ?? this.bar,
      surface: surface ?? this.surface,
      surfaceHigh: surfaceHigh ?? this.surfaceHigh,
      accent: accent ?? this.accent,
      onAccent: onAccent ?? this.onAccent,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      divider: divider ?? this.divider,
      hairline: hairline ?? this.hairline,
      info: info ?? this.info,
      warning: warning ?? this.warning,
      danger: danger ?? this.danger,
      success: success ?? this.success,
    );
  }

  @override
  AppColors lerp(ThemeExtension<AppColors>? other, double t) {
    if (other is! AppColors) return this;
    return AppColors(
      brightness: t < 0.5 ? brightness : other.brightness,
      background: Color.lerp(background, other.background, t)!,
      bar: Color.lerp(bar, other.bar, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceHigh: Color.lerp(surfaceHigh, other.surfaceHigh, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      onAccent: Color.lerp(onAccent, other.onAccent, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      divider: Color.lerp(divider, other.divider, t)!,
      hairline: Color.lerp(hairline, other.hairline, t)!,
      info: Color.lerp(info, other.info, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
      success: Color.lerp(success, other.success, t)!,
    );
  }
}

/// 页面里直接写 `context.colors.textSecondary`，省掉每次 Theme.of。
extension AppColorsContext on BuildContext {
  AppColors get colors => AppColors.of(this);
}

/// 封面 / 卡片没有图片时的渐变底色，跟内容 id 绑定，同一个内容颜色不会变。
/// 这两套渐变本身就是「图片感」的深色底，浅色主题下也保留，保证白字可读。
class AppPalette {
  const AppPalette._();

  static const List<List<Color>> _covers = <List<Color>>[
    <Color>[Color(0xFF123A2E), Color(0xFF1E7A57)],
    <Color>[Color(0xFF2A2140), Color(0xFF4F3C86)],
    <Color>[Color(0xFF3A2A1E), Color(0xFF8A5C33)],
    <Color>[Color(0xFF1B2A4A), Color(0xFF2E5C8C)],
    <Color>[Color(0xFF3A1E28), Color(0xFF8A3C5C)],
    <Color>[Color(0xFF14322E), Color(0xFF1F5F52)],
  ];

  static List<Color> cover(int seed) => _covers[seed.abs() % _covers.length];
}

/// 常用圆角。
class AppRadius {
  const AppRadius._();

  static const BorderRadius card = BorderRadius.all(Radius.circular(16));
  static const BorderRadius cover = BorderRadius.all(Radius.circular(10));
  static const BorderRadius pill = BorderRadius.all(Radius.circular(26));
}

/// 页面进场：fade + 轻微上移，比默认转场轻，也不会拖慢返回。
class FadeSlidePageTransitionsBuilder extends PageTransitionsBuilder {
  const FadeSlidePageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final CurvedAnimation curved = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    return FadeTransition(
      opacity: curved,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, 0.02),
          end: Offset.zero,
        ).animate(curved),
        child: child,
      ),
    );
  }
}

/// 生成主题。不传就还是深色，App 里浅深两套都注册给 MaterialApp。
ThemeData buildAppTheme([Brightness brightness = Brightness.dark]) {
  final AppColors palette = AppColors.forBrightness(brightness);
  final bool isDark = brightness == Brightness.dark;

  final ColorScheme scheme = ColorScheme(
    brightness: brightness,
    primary: palette.accent,
    onPrimary: palette.onAccent,
    secondary: palette.accent,
    onSecondary: palette.onAccent,
    error: isDark ? const Color(0xFFFF9B9B) : const Color(0xFFB3261E),
    onError: isDark ? const Color(0xFF3A1F22) : const Color(0xFFFFFFFF),
    surface: palette.surface,
    onSurface: palette.textPrimary,
    surfaceContainerHighest: palette.surfaceHigh,
    onSurfaceVariant: palette.textSecondary,
    outline: palette.divider,
  );

  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    scaffoldBackgroundColor: palette.background,
    dividerColor: palette.divider,
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: <TargetPlatform, PageTransitionsBuilder>{
        TargetPlatform.android: FadeSlidePageTransitionsBuilder(),
        TargetPlatform.fuchsia: FadeSlidePageTransitionsBuilder(),
        TargetPlatform.linux: FadeSlidePageTransitionsBuilder(),
        TargetPlatform.windows: FadeSlidePageTransitionsBuilder(),
        // iOS / macOS 保留系统侧滑返回手势
        TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
        TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
      },
    ),
    extensions: <ThemeExtension<dynamic>>[palette],
    appBarTheme: AppBarTheme(
      backgroundColor: palette.background,
      surfaceTintColor: Colors.transparent,
      foregroundColor: palette.textPrimary,
      elevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(
        fontSize: 18,
        fontWeight: FontWeight.w600,
        color: palette.textPrimary,
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: palette.surfaceHigh,
        foregroundColor: palette.textPrimary,
        minimumSize: const Size.fromHeight(50),
        shape: const RoundedRectangleBorder(borderRadius: AppRadius.pill),
        textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: palette.textPrimary,
        side: BorderSide(color: palette.divider),
        minimumSize: const Size.fromHeight(50),
        shape: const RoundedRectangleBorder(borderRadius: AppRadius.pill),
        textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: palette.accent,
        textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: palette.surfaceHigh,
      contentTextStyle: TextStyle(color: palette.textPrimary),
      behavior: SnackBarBehavior.floating,
    ),
  );
}
