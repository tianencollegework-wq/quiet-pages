import 'app_language.dart';

/// 接口出错时抛这个，message 可以直接显示给用户。
class ApiException implements Exception {
  const ApiException(
    this.message, {
    this.status,
    this.code,
    this.network = false,
  });

  final String message;
  final int? status;

  /// 服务器返回的机器可读错误码，例如 ai_consent_required。
  final String? code;

  /// true 表示根本没连上（断网、超时），不是服务器返回的错误
  final bool network;

  @override
  String toString() => message;
}

/// 把错误转成能直接显示的文案。
String apiErrorMessage(Object? error) =>
    error is ApiException
    ? error.message
    : tr('内容暂时打不开，请稍后再试');
