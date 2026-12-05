import 'dart:ui' show ImageFilter;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/app_language.dart';
import '../data/notifications.dart';
import '../data/session.dart';
import '../theme/app_theme.dart';
import 'xiaoqing_mascot.dart';

/// 图片请求的通行证只发给自己后端，避免外链封面把小组通行证带给图床。
/// 外部组件（比如开屏提醒的弹窗）也要用它，否则 /media 会 401。
Map<String, String> imageHeaders(String url) => _imageHeaders(url);

Map<String, String> _imageHeaders(String url) {
  final Uri? base = Uri.tryParse(AppSession.baseUrl);
  final Uri? target = Uri.tryParse(url);
  if (base == null || target == null) return const <String, String>{};
  final bool own =
      target.scheme == base.scheme &&
      target.host == base.host &&
      target.port == base.port;
  return own ? AppSession.headers : const <String, String>{};
}

/// 用系统浏览器 / 对应 App 打开链接（Zoom、YouTube、外部网页）。
Future<void> openExternal(BuildContext context, String? url) async {
  final String? target = url?.trim();
  if (target == null || target.isEmpty) return;
  final Uri? uri = Uri.tryParse(target);
  if (uri == null) {
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(tr('暂时打不开，请稍后再试'))));
    }
    return;
  }
  bool opened = false;
  try {
    opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (_) {
    opened = false;
  }
  if (!opened && context.mounted) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(tr('暂时打不开，请稍后再试'))));
  }
}

/// 加载失败时的提示 + 重试。
class ErrorView extends StatelessWidget {
  const ErrorView({
    super.key,
    required this.message,
    this.onRetry,
    this.retryLabel,
  });

  final String message;
  final VoidCallback? onRetry;

  /// 按钮不一定是「重试」，比如没报名时是「返回活动」。
  final String? retryLabel;

  @override
  Widget build(BuildContext context) {
    return _StateBlock(
      icon: Icons.cloud_off_rounded,
      message: tr(message),
      action: onRetry == null
          ? null
          : FilledButton.tonal(
              onPressed: onRetry,
              child: Text(retryLabel ?? tr('再试一次')),
            ),
    );
  }
}

/// 后端还没发布内容时的空状态。
class EmptyView extends StatelessWidget {
  const EmptyView({
    super.key,
    required this.text,
    this.icon = Icons.inbox_outlined,
  });

  final String text;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return _StateBlock(icon: icon, message: tr(text));
  }
}

/// 空状态和错误状态共用的排版：圆形图标 + 一句说明 + 可选按钮。
/// 两个状态长得一样，用户不用分辨「这是没内容还是出错了」，看文案就行。
class _StateBlock extends StatelessWidget {
  const _StateBlock({required this.icon, required this.message, this.action});

  final IconData icon;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              width: 60,
              height: 60,
              decoration: BoxDecoration(
                color: context.colors.surfaceHigh,
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 26, color: context.colors.textSecondary),
            ),
            const SizedBox(height: 16),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14,
                height: 1.6,
                color: context.colors.textSecondary,
              ),
            ),
            if (action != null) ...<Widget>[
              const SizedBox(height: 18),
              action!,
            ],
          ],
        ),
      ),
    );
  }
}

/// 图片加载完成时淡入，避免「啪」地一下冒出来。
Widget _fadeInFrame(
  BuildContext context,
  Widget child,
  int? frame,
  bool wasSynchronouslyLoaded,
) {
  if (wasSynchronouslyLoaded) return child;
  return AnimatedOpacity(
    opacity: frame == null ? 0 : 1,
    duration: const Duration(milliseconds: 240),
    curve: Curves.easeOut,
    child: child,
  );
}

/// 列表滚到底时的加载提示；这一页没加载出来时可以点一下重试。
class LoadMoreFooter extends StatelessWidget {
  const LoadMoreFooter({
    super.key,
    this.error,
    this.onRetry,
    this.done = false,
  });

  final String? error;
  final VoidCallback? onRetry;

  /// 已经取到最后一页：不再转圈，给一句明确的结束。
  final bool done;

  @override
  Widget build(BuildContext context) {
    if (error != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Center(
          child: TextButton(
            onPressed: onRetry,
            child: Text(tr('$error，点这里重试', '$error — tap to retry')),
          ),
        ),
      );
    }
    if (done) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 22),
        child: Center(
          child: Text(
            tr('没有更多了', 'No more to show'),
            style: TextStyle(
              fontSize: 12.5,
              color: context.colors.textSecondary,
            ),
          ),
        ),
      );
    }
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: 20),
      child: Center(
        child: SizedBox(
          width: 20,
          height: 20,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      ),
    );
  }
}

/// 顶部栏：Logo + 应用名 + 搜索 / 设置。
/// 参考 Ada Bible，主页面共用同一条顶栏。
class AppTopBar extends StatelessWidget {
  const AppTopBar({
    super.key,
    this.onTapSearch,
    this.onTapNotifications,
    this.onTapSettings,
    this.onTapAi,
  });

  final VoidCallback? onTapSearch;
  final VoidCallback? onTapNotifications;
  final VoidCallback? onTapSettings;

  /// 只有后台把小青打开并测试通过时才传进来；为 null 时完全不显示。
  final VoidCallback? onTapAi;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
      child: Row(
        children: <Widget>[
          const _AppLogo(),
          const SizedBox(width: 10),
          // 窄屏时名字可省略，右侧图标要保住。
          Expanded(
            child: Text(
              tr('青椒味', 'QJW'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
            ),
          ),
          if (onTapAi != null) _AiEntry(onTap: onTapAi!),
          _NotificationBell(onTap: onTapNotifications),
          _TopBarIcon(
            icon: Icons.search,
            tooltip: tr('搜索'),
            onTap: onTapSearch,
          ),
          _TopBarIcon(
            icon: Icons.settings_outlined,
            tooltip: tr('设置'),
            onTap: onTapSettings,
          ),
        ],
      ),
    );
  }
}

class _AppLogo extends StatelessWidget {
  const _AppLogo();

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: Image.asset(
        'assets/logo.webp',
        width: 36,
        height: 36,
        fit: BoxFit.cover,
        filterQuality: FilterQuality.medium,
      ),
    );
  }
}

/// 顶部铃铛 + 未读数。通知中心变了就自己刷新，不用整页重建。
class _NotificationBell extends StatelessWidget {
  const _NotificationBell({this.onTap});

  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: NotificationStore.instance,
      builder: (BuildContext context, Widget? _) {
        final int unread = NotificationStore.instance.unreadCount;
        return Stack(
          clipBehavior: Clip.none,
          children: <Widget>[
            _TopBarIcon(
              icon: Icons.notifications_none,
              tooltip: tr('通知', 'Notifications'),
              onTap: onTap,
            ),
            if (unread > 0)
              Positioned(
                right: 5,
                top: 3,
                child: IgnorePointer(
                  child: Container(
                    constraints: const BoxConstraints(minWidth: 16),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: context.colors.accent,
                      borderRadius: AppRadius.pill,
                    ),
                    child: Text(
                      unread > 9 ? '9+' : '$unread',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 9.5,
                        height: 1.35,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// 顶栏的小青入口：不是图标，是它本人 + 名字。
/// 窄屏放不下文字时只留头像，靠形象本身识别。
class _AiEntry extends StatelessWidget {
  const _AiEntry({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final bool withLabel = MediaQuery.sizeOf(context).width >= 360;

    return Tooltip(
      message: tr('小青', 'QJW AI'),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(19),
          child: Container(
            height: 38,
            padding: EdgeInsets.only(left: 4, right: withLabel ? 10 : 1),
            decoration: BoxDecoration(
              color: colors.accent.withValues(alpha: 0.13),
              borderRadius: BorderRadius.circular(19),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                XiaoqingMascot(size: 32, onTap: onTap),
                if (withLabel) ...<Widget>[
                  const SizedBox(width: 4),
                  Text(
                    tr('小青', 'QJW AI'),
                    style: TextStyle(
                      color: colors.accent,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      height: 1.1,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TopBarIcon extends StatelessWidget {
  const _TopBarIcon({required this.icon, this.tooltip, this.onTap});

  final IconData icon;
  final String? tooltip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      onPressed: onTap,
      tooltip: tooltip,
      color: context.colors.textPrimary,
      icon: Icon(icon, size: 24),
    );
  }
}

/// 图卡本体：图片 + 渐变占位底 + 左上高光 + 细描边，可叠加内容、可点击。
/// 图片统一走 imageUrl（后台下发），换图不用改界面代码。
class Artwork extends StatelessWidget {
  const Artwork({
    super.key,
    required this.colors,
    this.imageUrl,
    this.placeholder,
    this.aspectRatio = 16 / 9,
    this.stretch = false,
    this.fit = BoxFit.cover,
    this.showPlay = false,
    this.overlay,
    this.onTap,
  });

  final List<Color> colors;

  /// 后台下发的图片链接；为空或加载失败时显示渐变占位。
  final String? imageUrl;

  /// 图片还没来时显示的占位文案，也用作读屏标签。
  final String? placeholder;

  final double aspectRatio;

  /// 为 true 时填满父容器（首页轮播用）。
  final bool stretch;

  /// 图片的缩放方式。轮播用 contain，保证整张图都看得见，不被裁掉。
  final BoxFit fit;
  final bool showPlay;
  final Widget? overlay;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final String? label = (placeholder == null || placeholder!.isEmpty)
        ? null
        : placeholder;
    final Widget? fallback = label == null ? null : _Placeholder(text: label);
    final bool hasImage = imageUrl != null && imageUrl!.isNotEmpty;
    // 本地兜底图走 assets，后台下发的图片仍走网络
    final ImageProvider<Object>? image = !hasImage
        ? null
        : imageUrl!.startsWith('assets/')
        ? AssetImage(imageUrl!)
        : CachedNetworkImageProvider(
            imageUrl!,
            headers: _imageHeaders(imageUrl!),
          );

    final Widget art = ClipRRect(
      borderRadius: AppRadius.card,
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: colors,
              ),
            ),
          ),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: Alignment(-0.9, -1),
                radius: 1.3,
                colors: <Color>[Color(0x1FFFFFFF), Color(0x00FFFFFF)],
              ),
            ),
          ),
          // contain 时四周会留白：用同一张图模糊铺底，整张图完整显示又不空。
          if (hasImage && fit == BoxFit.contain) ...<Widget>[
            Positioned.fill(
              child: ImageFiltered(
                imageFilter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                child: Image(
                  image: image!,
                  fit: BoxFit.cover,
                  excludeFromSemantics: true,
                  errorBuilder: (
                    BuildContext context,
                    Object error,
                    StackTrace? stackTrace,
                  ) => const SizedBox.shrink(),
                ),
              ),
            ),
            const Positioned.fill(child: ColoredBox(color: Color(0x99000000))),
          ],
          if (hasImage)
            Positioned.fill(
              child: Image(
                image: image!,
                fit: fit,
                semanticLabel: label,
                frameBuilder: _fadeInFrame,
                errorBuilder: (
                  BuildContext context,
                  Object error,
                  StackTrace? stackTrace,
                ) => fallback ?? const SizedBox.shrink(),
              ),
            ),
          if (fallback != null && !hasImage) fallback,
          if (showPlay) const Center(child: _PlayBadge()),
          ?overlay,
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: AppRadius.card,
                  border: Border.all(color: context.colors.hairline),
                ),
              ),
            ),
          ),
          if (onTap != null)
            Positioned.fill(
              child: Material(
                color: Colors.transparent,
                child: InkWell(onTap: onTap),
              ),
            ),
        ],
      ),
    );

    if (stretch) {
      return art;
    }
    return AspectRatio(aspectRatio: aspectRatio, child: art);
  }
}

/// 图片还没来时的占位（渐变底 + 一行字）。
class _Placeholder extends StatelessWidget {
  const _Placeholder({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 18,
            height: 1.3,
            fontWeight: FontWeight.w700,
            color: Color(0xCCFFFFFF),
          ),
        ),
      ),
    );
  }
}

class _PlayBadge extends StatelessWidget {
  const _PlayBadge();

  @override
  Widget build(BuildContext context) {
    return const DecoratedBox(
      decoration: BoxDecoration(color: Colors.white, shape: BoxShape.circle),
      child: SizedBox(
        width: 64,
        height: 64,
        child: Icon(Icons.play_arrow_rounded, size: 40, color: Colors.black),
      ),
    );
  }
}

/// 大图卡片：文字压在图上（详情页、封面用）。
class PosterCard extends StatelessWidget {
  const PosterCard({
    super.key,
    required this.title,
    required this.colors,
    this.subtitle,
    this.tag,
    this.aspectRatio = 16 / 9,
    this.stretch = false,
    this.showPlay = false,
    this.imageUrl,
    this.onTap,
  });

  final String title;
  final String? subtitle;
  final String? tag;
  final List<Color> colors;
  final double aspectRatio;
  final bool stretch;
  final bool showPlay;

  /// 后台下发的封面图，没有就显示渐变 + 标题。
  final String? imageUrl;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Artwork(
      colors: colors,
      imageUrl: imageUrl,
      aspectRatio: aspectRatio,
      stretch: stretch,
      showPlay: showPlay,
      onTap: onTap,
      overlay: Positioned.fill(
        child: Stack(
          children: <Widget>[
            // 背景图亮的时候字会看不清，底部压一层渐变保证可读。
            const Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.center,
                      end: Alignment.bottomCenter,
                      colors: <Color>[Color(0x00000000), Color(0xCC000000)],
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              left: 18,
              right: 18,
              bottom: 16,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  if (tag != null) ...<Widget>[
                    _Tag(text: tag!),
                    const SizedBox(height: 8),
                  ],
                  Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 24,
                      height: 1.15,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                  if (subtitle != null) ...<Widget>[
                    const SizedBox(height: 4),
                    Text(
                      subtitle!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13,
                        color: Color(0xFFE0E0E5),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 首页内容块：图 + 下面的标题、副标题。Ada Bible 首页就是这个排版。
class ContentBlock extends StatelessWidget {
  const ContentBlock({
    super.key,
    required this.title,
    required this.colors,
    this.subtitle,
    this.aspectRatio = 16 / 8,
    this.showPlay = false,
    this.imageUrl,
    this.onTap,
  });

  final String title;
  final String? subtitle;
  final List<Color> colors;
  final double aspectRatio;
  final bool showPlay;
  final String? imageUrl;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    // 有没有后台图都一样：文字永远压在卡片上，有图就是背景图。
    return PosterCard(
      title: title,
      subtitle: subtitle,
      colors: colors,
      aspectRatio: aspectRatio,
      showPlay: showPlay,
      imageUrl: imageUrl,
      onTap: onTap,
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: Colors.white24,
        borderRadius: AppRadius.pill,
      ),
      child: Text(
        tr(text),
        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
      ),
    );
  }
}

/// 方形封面：渐变 + 一个字（没有图片资源时先用它占位）。
class CoverArt extends StatelessWidget {
  const CoverArt({
    super.key,
    required this.mark,
    required this.colors,
    this.size = 56,
    this.imageUrl,
  });

  final String mark;
  final List<Color> colors;
  final double size;

  /// 有封面就显示封面（横图会居中裁成 1:1 缩略图），没有才显示占位字。
  final String? imageUrl;

  @override
  Widget build(BuildContext context) {
    final Widget fallback = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: AppRadius.cover,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: colors,
        ),
      ),
      alignment: Alignment.center,
      child: Text(
        mark,
        style: TextStyle(
          fontSize: size * 0.4,
          fontWeight: FontWeight.w700,
          color: Colors.white,
        ),
      ),
    );

    final String? url = imageUrl;
    if (url == null || url.isEmpty) return fallback;

    return ClipRRect(
      borderRadius: AppRadius.cover,
      child: SizedBox(
        width: size,
        height: size,
        // 图片也走磁盘缓存：断网时看过的封面还能显示
        child: Image(
          image: CachedNetworkImageProvider(url, headers: _imageHeaders(url)),
          fit: BoxFit.cover,
          // 图没加载出来时退回渐变占位字，不留白块
          errorBuilder: (BuildContext context, Object error, StackTrace? _) =>
              fallback,
          frameBuilder:
              (
                BuildContext context,
                Widget child,
                int? frame,
                bool wasSynchronouslyLoaded,
              ) => frame == null
              ? fallback
              : _fadeInFrame(context, child, frame, wasSynchronouslyLoaded),
        ),
      ),
    );
  }
}

/// 顶部下划线式分类切换（内容、圣经共用）。
class SegmentedTabs extends StatelessWidget {
  const SegmentedTabs({
    super.key,
    required this.tabs,
    required this.index,
    required this.onChanged,
  });

  final List<String> tabs;
  final int index;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: context.colors.divider)),
      ),
      child: Row(
        children: List<Widget>.generate(tabs.length, (int i) {
          final bool selected = i == index;
          return Expanded(
            child: InkWell(
              onTap: () => onChanged(i),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 14),
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(
                      color: selected
                          ? context.colors.accent
                          : Colors.transparent,
                      width: 2,
                    ),
                  ),
                ),
                alignment: Alignment.center,
                child: Text(
                  tabs[i],
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: selected
                        ? context.colors.textPrimary
                        : context.colors.textSecondary,
                  ),
                ),
              ),
            ),
          );
        }),
      ),
    );
  }
}

/// 小节标题 + 右侧「更多」。
class SectionHeader extends StatelessWidget {
  const SectionHeader({
    super.key,
    required this.title,
    this.actionLabel = '更多',
    this.onAction,
  });

  final String title;
  final String actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Expanded(
          child: Text(
            tr(title),
            style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
          ),
        ),
        if (onAction != null)
          TextButton(onPressed: onAction, child: Text(tr(actionLabel))),
      ],
    );
  }
}

/// 图标 + 一行说明（时间、地点、经文这类）。
class InfoRow extends StatelessWidget {
  const InfoRow({super.key, required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(icon, size: 18, color: context.colors.textSecondary),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 14,
                height: 1.4,
                color: context.colors.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 横向列表项：左封面、中间标题副标题、右箭头。
class MediaTile extends StatelessWidget {
  const MediaTile({
    super.key,
    required this.title,
    required this.mark,
    required this.colors,
    this.subtitle,
    this.imageUrl,
    this.onTap,
  });

  final String title;
  final String mark;
  final List<Color> colors;
  final String? subtitle;

  /// 有封面就显示 1:1 缩略封面，不再显示占位字
  final String? imageUrl;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: <Widget>[
            CoverArt(mark: mark, colors: colors, imageUrl: imageUrl),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (subtitle != null) ...<Widget>[
                    const SizedBox(height: 3),
                    Text(
                      subtitle!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        color: context.colors.textSecondary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Icon(
              Icons.chevron_right,
              color: context.colors.textSecondary,
              size: 20,
            ),
          ],
        ),
      ),
    );
  }
}

/// 圆形动作按钮（分享 / 导航 / 笔记那类）。
class RoundAction extends StatelessWidget {
  const RoundAction({
    super.key,
    required this.icon,
    required this.label,
    this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Material(
          color: context.colors.surfaceHigh,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: SizedBox(width: 58, height: 58, child: Icon(icon, size: 24)),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          label,
          style: TextStyle(fontSize: 13, color: context.colors.textSecondary),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------- 骨架屏

/// 加载中的占位轮廓。
///
/// 比一个转圈稳：内容的形状先占住位置，数据回来时不会整页跳一下。
class _Shimmer extends StatefulWidget {
  const _Shimmer({required this.child});

  final Widget child;

  @override
  State<_Shimmer> createState() => _ShimmerState();
}

class _ShimmerState extends State<_Shimmer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final Color base = colors.surfaceHigh;
    final Color highlight = colors.brightness == Brightness.dark
        ? const Color(0xFF35353D)
        : const Color(0xFFFFFFFF);
    return AnimatedBuilder(
      animation: _controller,
      builder: (BuildContext context, Widget? child) {
        final double t = _controller.value * 2 - 1;
        return ShaderMask(
          blendMode: BlendMode.srcATop,
          shaderCallback: (Rect bounds) => LinearGradient(
            begin: Alignment(-1.6 + t * 2.4, -0.2),
            end: Alignment(-0.1 + t * 2.4, 0.2),
            colors: <Color>[base, highlight, base],
            stops: const <double>[0.25, 0.5, 0.75],
          ).createShader(bounds),
          child: child,
        );
      },
      child: widget.child,
    );
  }
}

/// 一块灰色占位；颜色由外层 _Shimmer 的渐变决定。
class SkeletonBox extends StatelessWidget {
  const SkeletonBox({
    super.key,
    this.width,
    required this.height,
    this.radius = 10,
  });

  final double? width;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(radius),
      ),
    );
  }
}

/// 列表骨架：左边缩略图，右边三行字。
class ListSkeleton extends StatelessWidget {
  const ListSkeleton({
    super.key,
    this.count = 5,
    this.heroHeight = 0,
    this.padding = const EdgeInsets.fromLTRB(16, 12, 16, 24),
  });

  final int count;
  final double heroHeight;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    return _Shimmer(
      child: SingleChildScrollView(
        physics: const NeverScrollableScrollPhysics(),
        padding: padding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            if (heroHeight > 0) ...<Widget>[
              SkeletonBox(
                width: double.infinity,
                height: heroHeight,
                radius: 18,
              ),
              const SizedBox(height: 22),
            ],
            for (int i = 0; i < count; i += 1) ...<Widget>[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  const SkeletonBox(width: 68, height: 68, radius: 14),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        const SizedBox(height: 4),
                        const SkeletonBox(
                          width: double.infinity,
                          height: 14,
                          radius: 6,
                        ),
                        const SizedBox(height: 10),
                        const SkeletonBox(width: 176, height: 12, radius: 6),
                        const SizedBox(height: 8),
                        const SkeletonBox(width: 104, height: 12, radius: 6),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 22),
            ],
          ],
        ),
      ),
    );
  }
}

/// 详情骨架：封面 + 标题 + 几段正文。
class DetailSkeleton extends StatelessWidget {
  const DetailSkeleton({super.key, this.showCover = true});

  final bool showCover;

  @override
  Widget build(BuildContext context) {
    return _Shimmer(
      child: SingleChildScrollView(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            if (showCover) ...<Widget>[
              const SkeletonBox(
                width: double.infinity,
                height: 190,
                radius: 18,
              ),
              const SizedBox(height: 20),
            ],
            const SkeletonBox(width: double.infinity, height: 22, radius: 8),
            const SizedBox(height: 12),
            const SkeletonBox(width: 150, height: 12, radius: 6),
            const SizedBox(height: 22),
            ...List<Widget>.generate(5, (int i) {
              return Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: SkeletonBox(
                  width: i == 4 ? 190 : double.infinity,
                  height: 12,
                  radius: 6,
                ),
              );
            }),
          ],
        ),
      ),
    );
  }
}
