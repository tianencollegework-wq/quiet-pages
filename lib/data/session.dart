import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import 'api_error.dart';
import 'app_language.dart';

/// 扫码得到的连接目标。二维码内容是 App 专用协议，不是网址。
class InviteTarget {
  const InviteTarget({required this.baseUrl, required this.invite});

  final String baseUrl;
  final String invite;

  /// 支持新版的 qingjiaowei:// 二维码；也兼容以前生成过的 https 邀请。
  static InviteTarget parse(String raw) {
    final String text = raw.trim();
    if (text.isEmpty) {
      throw ApiException(tr('没有读到二维码，请重新扫一次'));
    }

    final Uri? uri = Uri.tryParse(text);
    if (uri == null) {
      throw ApiException(tr('这不是有效的邀请二维码，请让管理员重新生成'));
    }

    if (uri.scheme == 'qingjiaowei' && uri.host == 'join') {
      return _build(
        uri.queryParameters['server'],
        uri.queryParameters['invite'],
      );
    }

    // 兼容旧二维码：以前把邀请放在 https 链接里
    if ((uri.scheme == 'https' || uri.scheme == 'http') &&
        uri.host.isNotEmpty) {
      final String origin =
          '${uri.scheme}://${uri.host}'
          '${uri.hasPort ? ':${uri.port}' : ''}';
      return _build(origin, uri.queryParameters['invite']);
    }

    throw ApiException(tr('这不是有效的邀请二维码，请让管理员重新生成'));
  }

  static InviteTarget _build(String? server, String? invite) {
    final String token = invite?.trim() ?? '';
    if (token.length < 12) {
      throw ApiException(tr('二维码不完整，请让管理员重新生成'));
    }
    final Uri? uri = Uri.tryParse(server?.trim() ?? '');
    if (uri == null || uri.host.isEmpty || uri.userInfo.isNotEmpty) {
      throw ApiException(tr('这个二维码不对，请让管理员重新生成'));
    }
    final bool secure = uri.scheme == 'https';
    final bool local = uri.scheme == 'http' && _isLoopback(uri.host);
    if (!secure && !local) {
      throw ApiException(tr('这个二维码不是安全连接，请让管理员重新生成'));
    }
    final String baseUrl =
        '${uri.scheme}://${uri.host}${uri.hasPort ? ':${uri.port}' : ''}';
    return InviteTarget(baseUrl: baseUrl, invite: token);
  }

  static bool _isLoopback(String host) =>
      host == 'localhost' || host == '127.0.0.1' || host == '::1';
}

/// 保存当前连接的服务器和设备通行证。
///
/// 通行证放在系统安全存储里（iOS Keychain / Android Keystore），
/// 不写进普通偏好设置，也不会显示在界面上。
class AppSession {
  AppSession._();

  static const String defaultBaseUrl = 'https://qingjiaoweiapi.gracelink.cc';
  static const String _baseKey = 'qjw.server';
  static const String _tokenKey = 'qjw.device_token';
  static const String _groupKey = 'qjw.group_name';
  static const String _deviceKey = 'qjw.device_name';

  static const FlutterSecureStorage _storage = FlutterSecureStorage();

  static String baseUrl = defaultBaseUrl;
  static String? token;
  static String? groupName;
  static String? deviceName;

  /// 后台给小组设的默认外观（system / light / dark），登录后由 ThemeController 接管。
  static String? groupThemeMode;

  static bool get connected => token != null && token!.isNotEmpty;

  /// App 里所有请求都带这个头；图片请求也要带。
  static Map<String, String> get headers => connected
      ? <String, String>{'authorization': 'Bearer $token'}
      : const <String, String>{};

  /// 从安全存储里恢复上次的连接。返回是否有可用的通行证。
  static Future<bool> restore() async {
    try {
      final String? savedBase = await _storage.read(key: _baseKey);
      final String? savedToken = await _storage.read(key: _tokenKey);
      if (savedToken == null || savedToken.isEmpty) return false;
      baseUrl = (savedBase == null || savedBase.isEmpty)
          ? defaultBaseUrl
          : savedBase;
      token = savedToken;
      groupName = await _storage.read(key: _groupKey);
      deviceName = await _storage.read(key: _deviceKey);
      return true;
    } catch (_) {
      // 安全存储暂时不可用时按未连接处理，不把旧令牌留在内存里
      token = null;
      return false;
    }
  }

  /// 用邀请换通行证。成功后立即生效，并写入安全存储。
  static Future<void> connect(String rawInvite) async {
    final InviteTarget target = InviteTarget.parse(rawInvite);
    final Uri uri = Uri.parse('${target.baseUrl}/api/join');
    final http.Response response;
    try {
      response = await http
          .post(
            uri,
            headers: const <String, String>{
              'accept': 'application/json',
              'content-type': 'application/json',
            },
            body: jsonEncode(<String, String>{
              'invite': target.invite,
              'deviceName': _deviceName(),
            }),
          )
          .timeout(const Duration(seconds: 15));
    } on TimeoutException {
      throw ApiException(tr('网络有点慢，稍等一下再试'));
    } catch (_) {
      throw ApiException(tr('连不上小组，检查一下网络再试'));
    }

    final String text = utf8.decode(response.bodyBytes, allowMalformed: true);
    dynamic body;
    if (text.isNotEmpty) {
      try {
        body = jsonDecode(text);
      } catch (_) {
        body = null;
      }
    }
    if (response.statusCode >= 400) {
      final String message = body is Map && body['error'] is String
          ? body['error'] as String
          : tr('邀请用不了，请让管理员重新发一个');
      throw ApiException(message, status: response.statusCode);
    }
    final String? newToken = body is Map && body['token'] is String
        ? body['token'] as String
        : null;
    if (newToken == null || newToken.isEmpty) {
      throw ApiException(tr('加入没有成功，请再试一次'));
    }

    baseUrl = target.baseUrl;
    token = newToken;
    groupName = body is Map && body['groupName'] is String
        ? body['groupName'] as String
        : null;
    deviceName = body is Map && body['deviceName'] is String
        ? body['deviceName'] as String
        : null;
    groupThemeMode = body is Map && body['themeMode'] is String
        ? body['themeMode'] as String
        : null;

    await _storage.write(key: _baseKey, value: baseUrl);
    await _storage.write(key: _tokenKey, value: newToken);
    if (groupName != null) {
      await _storage.write(key: _groupKey, value: groupName!);
    }
    if (deviceName != null) {
      await _storage.write(key: _deviceKey, value: deviceName!);
    }
  }

  /// 启动时轻量校验一次：设备被后台断开了就把本地连接清掉。
  /// 网络不通时返回 true，让用户还能离线读圣经。
  static Future<bool> stillValid() async {
    if (!connected) return false;
    try {
      final http.Response response = await http
          .get(
            Uri.parse('$baseUrl/api/session'),
            headers: <String, String>{...headers, 'accept': 'application/json'},
          )
          .timeout(const Duration(seconds: 8));
      if (response.statusCode == 401 || response.statusCode == 403) {
        await clear();
        return false;
      }
      if (response.statusCode == 200) {
        final dynamic body = jsonDecode(
          utf8.decode(response.bodyBytes, allowMalformed: true),
        );
        if (body is Map) {
          if (body['groupName'] is String) {
            groupName = body['groupName'] as String;
            await _storage.write(key: _groupKey, value: groupName!);
          }
          if (body['deviceName'] is String) {
            deviceName = body['deviceName'] as String;
            await _storage.write(key: _deviceKey, value: deviceName!);
          }
          if (body['themeMode'] is String) {
            groupThemeMode = body['themeMode'] as String;
          }
        }
      }
      return true;
    } catch (_) {
      return true;
    }
  }

  /// 通知后端把这台设备注销掉；网络失败不影响本地退出。
  static Future<void> revokeRemote() async {
    if (!connected) return;
    try {
      await http
          .post(
            Uri.parse('$baseUrl/api/device/revoke'),
            headers: <String, String>{...headers, 'accept': 'application/json'},
          )
          .timeout(const Duration(seconds: 5));
    } catch (_) {
      // 本地已经清掉，服务器那头可以在后台手动断开
    }
  }

  static Future<void> clear() async {
    token = null;
    groupName = null;
    deviceName = null;
    groupThemeMode = null;
    baseUrl = defaultBaseUrl;
    try {
      await _storage.delete(key: _baseKey);
      await _storage.delete(key: _tokenKey);
      await _storage.delete(key: _groupKey);
      await _storage.delete(key: _deviceKey);
    } catch (_) {
      // 存储本来就读不到时，也没什么可清的
    }
  }

  static String _deviceName() {
    if (kIsWeb) return tr('网页', 'Web');
    switch (defaultTargetPlatform) {
      case TargetPlatform.iOS:
        return 'iPhone';
      case TargetPlatform.android:
        return tr('Android 手机', 'Android phone');
      case TargetPlatform.macOS:
        return 'Mac';
      case TargetPlatform.windows:
        return 'Windows';
      case TargetPlatform.linux:
        return 'Linux';
      case TargetPlatform.fuchsia:
        return tr('手机', 'Phone');
    }
  }
}
