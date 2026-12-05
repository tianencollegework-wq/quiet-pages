import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'app_language.dart';

/// 官网发布后台的公开接口，和小组后端没有关系。
const String releaseLatestUrl =
    'https://qingjiaowei-release.gracelink.cc/api/latest';

const String _skippedCodeKey = 'app_update_skipped_code';

class AppUpdateInfo {
  const AppUpdateInfo({
    required this.versionName,
    required this.versionCode,
    required this.currentVersionName,
    required this.notes,
    required this.mandatory,
    required this.size,
    required this.downloadUrl,
  });

  final String versionName;
  final int versionCode;
  final String currentVersionName;
  final String notes;
  final bool mandatory;
  final int size;
  final String downloadUrl;

  String get sizeLabel {
    if (size <= 0) return '';
    if (size >= 1024 * 1024) {
      return '${(size / 1024 / 1024).toStringAsFixed(1)} MB';
    }
    return '${(size / 1024).toStringAsFixed(0)} KB';
  }

  /// 发布接口字段变了也不崩，缺什么就按不可用处理。
  static AppUpdateInfo? fromPayload(
    Map<String, dynamic> payload, {
    required String currentVersionName,
  }) {
    final int versionCode = (payload['versionCode'] as num?)?.toInt() ?? 0;
    if (versionCode <= 0) return null;

    final String rawUrl = (payload['downloadUrl'] as String?)?.trim() ?? '';
    final Uri? uri = Uri.tryParse(rawUrl);
    if (uri == null ||
        !uri.hasScheme ||
        (uri.scheme != 'https' && uri.scheme != 'http')) {
      return null;
    }

    final String rawVersionName =
        (payload['versionName'] as String?)?.trim() ?? '';
    final String versionName = rawVersionName.isEmpty
        ? tr('新版本')
        : rawVersionName;
    final String notes = (payload['notes'] as String?)?.trim() ?? '';
    final int size = (payload['size'] as num?)?.toInt() ?? 0;

    return AppUpdateInfo(
      versionName: versionName,
      versionCode: versionCode,
      currentVersionName: currentVersionName,
      notes: notes,
      mandatory: payload['mandatory'] == true,
      size: size,
      downloadUrl: rawUrl,
    );
  }
}

/// 版本号更大才提示；普通更新可以点「稍后」，强制更新每次都会弹。
bool shouldOfferUpdate({
  required int currentCode,
  required int remoteCode,
  required bool mandatory,
  required int skippedCode,
}) {
  if (remoteCode <= currentCode) return false;
  if (!mandatory && skippedCode >= remoteCode) return false;
  return true;
}

/// 启动时静默检查。没网、接口慢、返回不对，都当没有更新，绝不挡启动。
Future<AppUpdateInfo?> findAppUpdate() async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return null;

  try {
    final PackageInfo packageInfo = await PackageInfo.fromPlatform();
    final int currentCode = int.tryParse(packageInfo.buildNumber) ?? 0;
    if (currentCode <= 0) return null;

    final http.Response response = await http
        .get(Uri.parse(releaseLatestUrl))
        .timeout(const Duration(seconds: 6));
    if (response.statusCode != 200) return null;

    final Object? decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! Map) return null;

    final AppUpdateInfo? update = AppUpdateInfo.fromPayload(
      Map<String, dynamic>.from(decoded),
      currentVersionName: packageInfo.version,
    );
    if (update == null) return null;

    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final int skippedCode = prefs.getInt(_skippedCodeKey) ?? 0;
    if (!shouldOfferUpdate(
      currentCode: currentCode,
      remoteCode: update.versionCode,
      mandatory: update.mandatory,
      skippedCode: skippedCode,
    )) {
      return null;
    }
    return update;
  } catch (_) {
    return null;
  }
}

/// 手动检查的结果：有新版本、已经最新、或者没查成（没网 / 平台不支持）。
enum AppUpdateCheckResult { update, latest, unavailable }

class AppUpdateCheck {
  const AppUpdateCheck(this.result, [this.update]);

  final AppUpdateCheckResult result;
  final AppUpdateInfo? update;
}

/// 设置页点「检查更新」走这里：不受「稍后提醒」影响，没查成要明确告诉用户。
Future<AppUpdateCheck> checkAppUpdateManually() async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
    return const AppUpdateCheck(AppUpdateCheckResult.unavailable);
  }

  try {
    final PackageInfo packageInfo = await PackageInfo.fromPlatform();
    final int currentCode = int.tryParse(packageInfo.buildNumber) ?? 0;
    if (currentCode <= 0) {
      return const AppUpdateCheck(AppUpdateCheckResult.unavailable);
    }

    final http.Response response = await http
        .get(Uri.parse(releaseLatestUrl))
        .timeout(const Duration(seconds: 8));
    if (response.statusCode != 200) {
      return const AppUpdateCheck(AppUpdateCheckResult.unavailable);
    }

    final Object? decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! Map) {
      return const AppUpdateCheck(AppUpdateCheckResult.unavailable);
    }

    final AppUpdateInfo? update = AppUpdateInfo.fromPayload(
      Map<String, dynamic>.from(decoded),
      currentVersionName: packageInfo.version,
    );
    if (update == null) {
      return const AppUpdateCheck(AppUpdateCheckResult.unavailable);
    }
    if (update.versionCode <= currentCode) {
      return const AppUpdateCheck(AppUpdateCheckResult.latest);
    }
    return AppUpdateCheck(AppUpdateCheckResult.update, update);
  } catch (_) {
    return const AppUpdateCheck(AppUpdateCheckResult.unavailable);
  }
}

/// 点「稍后」后，这个版本不再主动打扰；出了更新的版本还会再提示。
Future<void> skipAppUpdate(int versionCode) async {
  try {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final int skipped = prefs.getInt(_skippedCodeKey) ?? 0;
    if (versionCode > skipped) {
      await prefs.setInt(_skippedCodeKey, versionCode);
    }
  } catch (_) {
    // 记不住就算了，下次启动再提示一次
  }
}

Future<bool> openAppUpdateDownload(AppUpdateInfo update) async {
  try {
    return await launchUrl(
      Uri.parse(update.downloadUrl),
      mode: LaunchMode.externalApplication,
    );
  } catch (_) {
    return false;
  }
}
