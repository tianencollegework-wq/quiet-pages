import 'package:flutter/material.dart';

import '../data/app_language.dart';
import '../data/app_update.dart';
import '../theme/app_theme.dart';

/// 启动时的更新提示。普通更新可以稍后，强制更新只能去下载。
Future<void> showAppUpdateDialog(BuildContext context, AppUpdateInfo update) {
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (BuildContext dialogContext) {
      final AppColors colors = dialogContext.colors;

      Future<void> skip() async {
        await skipAppUpdate(update.versionCode);
        if (dialogContext.mounted) Navigator.of(dialogContext).pop();
      }

      Future<void> download() async {
        final bool opened = await openAppUpdateDownload(update);
        if (!dialogContext.mounted) return;
        if (!opened) {
          ScaffoldMessenger.of(dialogContext)
              .showSnackBar(
                SnackBar(content: Text(tr('打不开下载页面，请稍后再试'))),
              );
          return;
        }
        if (!update.mandatory) Navigator.of(dialogContext).pop();
      }

      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (bool didPop, Object? _) async {
          if (didPop || update.mandatory) return;
          await skip();
        },
        child: AlertDialog(
          icon: Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              color: colors.accent.withValues(alpha: 0.12),
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.system_update_rounded,
              color: colors.accent,
              size: 25,
            ),
          ),
          title: Text(
            update.mandatory ? tr('需要更新后才能继续') : tr('发现新版本'),
          ),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420, maxHeight: 380),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    '${update.currentVersionName} → ${update.versionName}',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: colors.textPrimary,
                    ),
                  ),
                  if (update.sizeLabel.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 4),
                    Text(
                      tr(
                        '安装包 ${update.sizeLabel}，建议在 Wi-Fi 下更新',
                        'Download size ${update.sizeLabel}; Wi-Fi is recommended',
                      ),
                      style: TextStyle(
                        fontSize: 12.5,
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                  const SizedBox(height: 18),
                  Text(
                    tr('这次更新'),
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: colors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    update.notes.isEmpty
                        ? tr('修复问题，改进使用体验。')
                        : update.notes,
                    style: TextStyle(
                      fontSize: 14,
                      height: 1.6,
                      color: colors.textSecondary,
                    ),
                  ),
                  if (update.mandatory) ...<Widget>[
                    const SizedBox(height: 16),
                    Text(
                      tr('这个版本必须更新后才能继续使用。'),
                      style: TextStyle(
                        fontSize: 12.5,
                        color: colors.danger,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: <Widget>[
            if (!update.mandatory)
              TextButton(onPressed: skip, child: Text(tr('稍后'))),
            FilledButton.icon(
              onPressed: download,
              icon: const Icon(Icons.download_rounded, size: 18),
              label: Text(tr('去下载')),
            ),
          ],
        ),
      );
    },
  );
}
