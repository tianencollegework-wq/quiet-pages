import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../data/app_language.dart';
import '../data/app_update.dart';
import '../theme/app_theme.dart';
import '../widgets/app_update_dialog.dart';

/// 设置里的“关于”二级页：版本、更新和圣经资料说明。
class SettingsAboutPage extends StatefulWidget {
  const SettingsAboutPage({super.key});

  @override
  State<SettingsAboutPage> createState() => _SettingsAboutPageState();
}

class _SettingsAboutPageState extends State<SettingsAboutPage> {
  String _appVersion = '';
  bool _checkingUpdate = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    String version = '';
    try {
      version = (await PackageInfo.fromPlatform()).version;
    } catch (_) {
      // 拿不到就显示占位，不影响这一页
    }
    if (!mounted) return;
    setState(() => _appVersion = version);
  }

  /// 手动查一次更新：有新版本直接弹窗，没有就明确说一声。
  Future<void> _checkUpdate() async {
    if (_checkingUpdate) return;
    if (kIsWeb) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr('网页版刷新页面就是最新版', 'The web version updates whenever you refresh'),
          ),
        ),
      );
      return;
    }
    setState(() => _checkingUpdate = true);
    final AppUpdateCheck check = await checkAppUpdateManually();
    if (!mounted) return;
    setState(() => _checkingUpdate = false);

    switch (check.result) {
      case AppUpdateCheckResult.update:
        final AppUpdateInfo? update = check.update;
        if (update != null) await showAppUpdateDialog(context, update);
      case AppUpdateCheckResult.latest:
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              _appVersion.isEmpty
                  ? tr('已经是最新版本', 'You are on the latest version')
                  : tr(
                      '已经是最新版本（$_appVersion）',
                      'You are on the latest version ($_appVersion)',
                    ),
            ),
          ),
        );
      case AppUpdateCheckResult.unavailable:
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              tr(
                '没检查成功，确认网络后再试一次',
                'Could not check; check your connection and try again',
              ),
            ),
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          onPressed: () => Navigator.of(context).maybePop(),
          tooltip: tr('返回'),
          icon: const Icon(Icons.arrow_back),
        ),
        title: Text(tr('关于 QJW', 'About QJW')),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 36),
        children: <Widget>[
          _card(<Widget>[
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 16),
              leading: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Image.asset(
                  'assets/logo.webp',
                  width: 28,
                  height: 28,
                  fit: BoxFit.cover,
                ),
              ),
              title: Text(tr('青椒味', 'QJW')),
              subtitle: Text(tr('小组内容与聚会信息')),
              trailing: Text(
                _appVersion.isEmpty
                    ? tr('版本')
                    : tr('版本 $_appVersion', 'Version $_appVersion'),
                style: TextStyle(
                  fontSize: 12.5,
                  color: context.colors.textSecondary,
                ),
              ),
            ),
            // 版本更新只走 Android 发布页；iOS 由 App Store 更新，不显示外部下载入口。
            if (defaultTargetPlatform != TargetPlatform.iOS)
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                leading: Icon(
                  Icons.system_update_alt,
                  color: context.colors.accent,
                ),
                title: Text(tr('检查更新', 'Check for updates')),
                subtitle: Text(
                  _appVersion.isEmpty
                      ? tr('看看有没有新版本')
                      : tr('当前 $_appVersion', 'Current $_appVersion'),
                ),
                trailing: _checkingUpdate
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Icon(
                        Icons.chevron_right,
                        size: 20,
                        color: context.colors.textSecondary,
                      ),
                onTap: _checkingUpdate ? null : _checkUpdate,
              ),
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 16),
              leading: Icon(
                Icons.menu_book_outlined,
                color: context.colors.textSecondary,
              ),
              title: Text(tr('圣经')),
              subtitle: Text(
                tr(
                  '和合本 · 没有网络也能读',
                  'World English Bible · Works offline',
                ),
              ),
            ),
          ]),
        ],
      ),
    );
  }

  Widget _card(List<Widget> children) {
    final List<Widget> items = <Widget>[];
    for (int i = 0; i < children.length; i += 1) {
      items.add(children[i]);
      if (i != children.length - 1) {
        items.add(Divider(height: 1, color: context.colors.divider));
      }
    }
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: AppRadius.card,
      ),
      child: Column(children: items),
    );
  }
}
