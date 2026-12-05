import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// 本机应用锁。密码只在本机校验，不上传，也不保存明文。
class AppLock {
  AppLock._();

  static const String _enabledKey = 'qjw.lock.enabled';
  static const String _saltKey = 'qjw.lock.salt';
  static const String _hashKey = 'qjw.lock.hash';
  static const int _rounds = 20000;

  static const FlutterSecureStorage _storage = FlutterSecureStorage();

  static Future<bool> isEnabled() async {
    try {
      final String? enabled = await _storage.read(key: _enabledKey);
      final String? hash = await _storage.read(key: _hashKey);
      return enabled == '1' && hash != null && hash.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  /// 设置或修改密码。传空字符串或 null 表示关闭。
  static Future<void> setPin(String? pin) async {
    if (pin == null || pin.isEmpty) {
      await clear();
      return;
    }
    final String salt = _randomSalt();
    final String hash = _hash(salt, pin);
    await _storage.write(key: _saltKey, value: salt);
    await _storage.write(key: _hashKey, value: hash);
    await _storage.write(key: _enabledKey, value: '1');
  }

  static Future<bool> verify(String pin) async {
    try {
      final String? salt = await _storage.read(key: _saltKey);
      final String? hash = await _storage.read(key: _hashKey);
      if (salt == null || hash == null) return false;
      return _constantTimeEquals(_hash(salt, pin), hash);
    } catch (_) {
      return false;
    }
  }

  static Future<void> clear() async {
    try {
      await _storage.delete(key: _enabledKey);
      await _storage.delete(key: _saltKey);
      await _storage.delete(key: _hashKey);
    } catch (_) {
      // 没设过锁就没有可清的
    }
  }

  static String _randomSalt() {
    final Random random = Random.secure();
    final List<int> bytes = List<int>.generate(16, (_) => random.nextInt(256));
    return base64Encode(bytes);
  }

  static String _hash(String salt, String pin) {
    List<int> value = utf8.encode('$salt:$pin');
    for (int i = 0; i < _rounds; i += 1) {
      value = sha256.convert(value).bytes;
    }
    return base64Encode(value);
  }

  static bool _constantTimeEquals(String a, String b) {
    if (a.length != b.length) return false;
    int diff = 0;
    for (int i = 0; i < a.length; i += 1) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }
}
