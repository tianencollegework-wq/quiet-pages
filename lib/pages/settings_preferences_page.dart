import 'dart:async';

import 'package:flutter/material.dart';

import '../data/app_language.dart';
import '../data/bible_prefs.dart';
import '../data/pdf_cache.dart';
import '../data/theme_controller.dart';
import '../theme/app_theme.dart';
import 'notification_settings_page.dart';

/// 设置里的二级页：通知、外观、语言、圣经阅读和缓存清理。
/// 主设置页只保留入口，避免所有选项堆在一页。
class SettingsPreferencesPage extends StatefulWidget {
  const SettingsPreferencesPage({super.key});

  @override
  State<SettingsPreferencesPage> createState() =>
      _SettingsPreferencesPageState();
}

class _SettingsPreferencesPageState extends State<SettingsPreferencesPage> {
  double _fontSize = BiblePrefs.defaultFontSize;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final double size = await BiblePrefs.fontSize();
    if (!mounted) return;
    setState(() {
      _fontSize = size;
      _loading = false;
    });
  }

  Future<void> _confirmClearReading() async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(tr('清除阅读记录？')),
        content: Text(tr('会忘记上次读到的位置，圣经字号也会恢复默认。')),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(tr('取消')),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(dialogContext).colorScheme.error,
            ),
            child: Text(tr('清除')),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await BiblePrefs.clearAll();
    if (!mounted) return;
    setState(() => _fontSize = BiblePrefs.defaultFontSize);
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(tr('已清除阅读记录'))));
  }

  Future<void> _clearPdfCache() async {
    await PdfCache.clear();
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(tr('已清除资料缓存'))));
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
        title: Text(tr('偏好设置', 'Preferences')),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 36),
              children: <Widget>[
                const _SectionLabel('通知', 'Notifications'),
                _card(<Widget>[
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                    leading: Icon(
                      Icons.notifications_active_outlined,
                      color: context.colors.accent,
                    ),
                    title: Text(tr('通知', 'Notifications')),
                    subtitle: Text(tr('新内容、聚会和作业提醒')),
                    trailing: Icon(
                      Icons.chevron_right,
                      size: 20,
                      color: context.colors.textSecondary,
                    ),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (BuildContext _) =>
                            const NotificationSettingsPage(),
                      ),
                    ),
                  ),
                ]),
                const SizedBox(height: 24),
                const _SectionLabel('外观', 'Appearance'),
                _appearanceCard(),
                const SizedBox(height: 24),
                const _SectionLabel('语言', 'Language'),
                _languageCard(),
                const SizedBox(height: 24),
                const _SectionLabel('阅读', 'Reading'),
                _readingCard(),
                const SizedBox(height: 24),
                const _SectionLabel('清理', 'Storage'),
                _card(<Widget>[
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                    leading: Icon(
                      Icons.delete_outline,
                      color: context.colors.danger,
                    ),
                    title: Text(tr('清除阅读记录')),
                    subtitle: Text(tr('忘记上次读到的位置，字号恢复默认')),
                    trailing: Icon(
                      Icons.chevron_right,
                      size: 20,
                      color: context.colors.textSecondary,
                    ),
                    onTap: _confirmClearReading,
                  ),
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                    leading: Icon(
                      Icons.picture_as_pdf_outlined,
                      color: context.colors.textSecondary,
                    ),
                    title: Text(tr('清除资料缓存')),
                    subtitle: Text(tr('删除已下载的讲义，下次打开需要重新下载')),
                    trailing: Icon(
                      Icons.chevron_right,
                      size: 20,
                      color: context.colors.textSecondary,
                    ),
                    onTap: _clearPdfCache,
                  ),
                ]),
              ],
            ),
    );
  }

  Widget _appearanceCard() {
    final ThemeController controller = ThemeController.instance;
    return ListenableBuilder(
      listenable: controller,
      builder: (BuildContext context, Widget? _) {
        final ThemeMode selected = controller.mode;

        Widget option(ThemeMode mode, String label, IconData icon) {
          final bool active = selected == mode;
          return Expanded(
            child: InkWell(
              borderRadius: AppRadius.pill,
              onTap: active ? null : () => unawaited(controller.choose(mode)),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOut,
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(
                  color: active ? context.colors.surface : Colors.transparent,
                  borderRadius: AppRadius.pill,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[
                    Icon(
                      icon,
                      size: 16,
                      color: active
                          ? context.colors.accent
                          : context.colors.textSecondary,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      label,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight:
                            active ? FontWeight.w600 : FontWeight.w400,
                        color: active
                            ? context.colors.accent
                            : context.colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }

        return Container(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          decoration: BoxDecoration(
            color: context.colors.surface,
            borderRadius: AppRadius.card,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Icon(
                    Icons.brightness_6_outlined,
                    size: 20,
                    color: context.colors.accent,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      tr('显示方式'),
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 3),
              Text(
                controller.hasLocalChoice
                    ? tr('只影响这台手机，选好马上生效。')
                    : tr('还没单独设置，先跟小组的默认外观；选了就只影响这台手机。'),
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.5,
                  color: context.colors.textSecondary,
                ),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: context.colors.surfaceHigh,
                  borderRadius: AppRadius.pill,
                ),
                child: Row(
                  children: <Widget>[
                    option(ThemeMode.system, tr('跟随系统'), Icons.brightness_auto),
                    option(
                      ThemeMode.light,
                      tr('浅色'),
                      Icons.light_mode_outlined,
                    ),
                    option(ThemeMode.dark, tr('深色'), Icons.dark_mode_outlined),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _languageCard() {
    final AppLanguageController controller = AppLanguageController.instance;
    return ListenableBuilder(
      listenable: controller,
      builder: (BuildContext context, Widget? _) {
        Widget option(AppLanguage language, String label) {
          final bool active = controller.preference == language;
          return Expanded(
            child: InkWell(
              borderRadius: AppRadius.pill,
              onTap: active
                  ? null
                  : () => unawaited(controller.choose(language)),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOut,
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(
                  color: active ? context.colors.surface : Colors.transparent,
                  borderRadius: AppRadius.pill,
                ),
                child: Text(
                  label,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                    color: active
                        ? context.colors.accent
                        : context.colors.textSecondary,
                  ),
                ),
              ),
            ),
          );
        }

        return Container(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          decoration: BoxDecoration(
            color: context.colors.surface,
            borderRadius: AppRadius.card,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Icon(Icons.translate, size: 20, color: context.colors.accent),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      tr('界面语言'),
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 3),
              Text(
                tr('默认跟随手机系统，切换后立即生效，只影响这台手机。'),
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.5,
                  color: context.colors.textSecondary,
                ),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: context.colors.surfaceHigh,
                  borderRadius: AppRadius.pill,
                ),
                child: Row(
                  children: <Widget>[
                    option(AppLanguage.system, tr('跟随系统')),
                    option(AppLanguage.zh, tr('中文')),
                    option(AppLanguage.en, 'English'),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _readingCard() {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: AppRadius.card,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(Icons.format_size, size: 20, color: context.colors.accent),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  tr('圣经字号'),
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Text(
                '${_fontSize.round()}',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: context.colors.accent,
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            tr('选一个读起来舒服的字号。'),
            style: TextStyle(
              fontSize: 12.5,
              color: context.colors.textSecondary,
            ),
          ),
          Row(
            children: <Widget>[
              Text(
                tr('小'),
                style: TextStyle(
                  fontSize: 12,
                  color: context.colors.textSecondary,
                ),
              ),
              Expanded(
                child: Slider(
                  value: _fontSize,
                  min: BiblePrefs.minFontSize,
                  max: BiblePrefs.maxFontSize,
                  divisions: (BiblePrefs.maxFontSize - BiblePrefs.minFontSize)
                      .round(),
                  onChanged: (double value) =>
                      setState(() => _fontSize = value),
                  onChangeEnd: BiblePrefs.saveFontSize,
                ),
              ),
              Text(
                tr('大'),
                style: TextStyle(
                  fontSize: 12,
                  color: context.colors.textSecondary,
                ),
              ),
            ],
          ),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(15),
            decoration: BoxDecoration(
              color: context.colors.surfaceHigh,
              borderRadius: AppRadius.cover,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  tr(
                    '耶和华是我的牧者，我必不致缺乏。',
                    'The LORD is my shepherd; I shall not want.',
                  ),
                  style: TextStyle(fontSize: _fontSize, height: 1.85),
                ),
                const SizedBox(height: 6),
                Text(
                  tr('诗篇 23:1', 'Psalm 23:1'),
                  style: TextStyle(
                    fontSize: 11.5,
                    letterSpacing: 1,
                    color: context.colors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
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

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text, [this.en]);

  final String text;
  final String? en;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
      child: Text(
        tr(text, en),
        style: TextStyle(
          fontSize: 12,
          letterSpacing: 1.4,
          fontWeight: FontWeight.w600,
          color: context.colors.textSecondary,
        ),
      ),
    );
  }
}
