import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../data/app_language.dart';
import '../data/models.dart';
import '../theme/app_theme.dart';
import 'app_widgets.dart';

/// 打开 App 时的提醒弹窗。
/// 返回 true 表示用户点了主按钮（算完成），false 表示关掉了（下次还弹）。
Future<bool> showAppPopup(BuildContext context, AppPopup popup) async {
  final bool? result = await showDialog<bool>(
    context: context,
    barrierDismissible: true,
    builder: (BuildContext dialogContext) => _AppPopupDialog(popup: popup),
  );
  return result == true;
}

/// 后台没填按钮文字时，按目标类型给一个本地化的默认值。
String popupButtonLabel(AppPopup popup) {
  final String? custom = popup.buttonLabel?.trim();
  if (custom != null && custom.isNotEmpty) return custom;
  switch (popup.targetKind) {
    case 'event':
      return tr('立即报名', 'Sign up now');
    case 'none':
      return tr('知道了', 'Got it');
    default:
      return tr('查看详情', 'View details');
  }
}

class _AppPopupDialog extends StatelessWidget {
  const _AppPopupDialog({required this.popup});

  final AppPopup popup;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final String? imageUrl = popup.imageUrl?.trim();
    final bool hasImage = imageUrl != null && imageUrl.isNotEmpty;
    final String? body = popup.body?.trim();
    final bool hasBody = body != null && body.isNotEmpty;

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 40),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: Material(
          color: colors.surface,
          borderRadius: BorderRadius.circular(20),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            children: <Widget>[
              Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  if (hasImage)
                    AspectRatio(
                      aspectRatio: 16 / 8,
                      child: Image(
                        // 媒体文件要带设备通行证，和首页轮播、封面走同一套头
                        image: CachedNetworkImageProvider(
                          imageUrl,
                          headers: imageHeaders(imageUrl),
                        ),
                        fit: BoxFit.cover,
                        errorBuilder:
                            (BuildContext _, Object _, StackTrace? _) =>
                                _imageFallback(colors),
                      ),
                    ),
                  Padding(
                    padding: EdgeInsets.fromLTRB(
                      20,
                      hasImage ? 16 : 28,
                      20,
                      20,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        if (!hasImage) ...<Widget>[
                          Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              color: colors.accent.withValues(alpha: 0.12),
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              Icons.campaign_outlined,
                              size: 23,
                              color: colors.accent,
                            ),
                          ),
                          const SizedBox(height: 14),
                        ],
                        Text(
                          popup.title,
                          style: const TextStyle(
                            fontSize: 17,
                            height: 1.4,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (hasBody) ...<Widget>[
                          const SizedBox(height: 8),
                          Text(
                            body,
                            maxLines: 4,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14,
                              height: 1.6,
                              color: colors.textSecondary,
                            ),
                          ),
                        ],
                        const SizedBox(height: 20),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton(
                            onPressed: () =>
                                Navigator.of(context).pop(true),
                            child: Text(popupButtonLabel(popup)),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              Positioned(
                top: 8,
                right: 8,
                child: Material(
                  color: hasImage
                      ? Colors.black.withValues(alpha: 0.45)
                      : colors.background.withValues(alpha: 0.72),
                  shape: const CircleBorder(),
                  child: IconButton(
                    tooltip: tr('关闭', 'Close'),
                    iconSize: 18,
                    visualDensity: VisualDensity.compact,
                    color: hasImage ? Colors.white : colors.textSecondary,
                    onPressed: () => Navigator.of(context).pop(false),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _imageFallback(AppColors colors) {
    return Container(
      color: colors.surfaceHigh,
      alignment: Alignment.center,
      child: Icon(
        Icons.campaign_outlined,
        size: 34,
        color: colors.textSecondary,
      ),
    );
  }
}
