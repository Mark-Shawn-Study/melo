import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/melo_exception.dart';
import '../../../core/network/dio_provider.dart';
import '../../../core/config/app_config.dart';
import 'melo_auth_models.dart';

/// melo-server 的账号认证接口。
class MeloAuthApi {
  MeloAuthApi(this._dio);

  final Dio _dio;

  Future<MeloAuthSession> login({
    required String email,
    required String password,
  }) async {
    final payload = await _post('/api/v1/auth/login', {
      'email': email,
      'password': password,
    });
    return _parse(() => MeloAuthSession.fromJson(payload));
  }

  Future<EmailCodeSent> sendRegistrationCode(String email) async {
    final payload = await _post('/api/v1/auth/email-code', {'email': email});
    return EmailCodeSent(
      expiresInSeconds: (payload['expiresInSeconds'] as num?)?.toInt() ?? 600,
      debugCode: payload['debugCode'] as String?,
    );
  }

  Future<MeloAuthSession> register({
    required String email,
    required String code,
    required String password,
    required String displayName,
    required String signature,
  }) async {
    final payload = await _post('/api/v1/auth/register', {
      'email': email,
      'code': code,
      'password': password,
      if (displayName.trim().isNotEmpty) 'displayName': displayName.trim(),
      if (signature.trim().isNotEmpty) 'signature': signature.trim(),
    });
    return _parse(() => MeloAuthSession.fromJson(payload));
  }

  Future<MeloAuthTokens> refresh(String refreshToken) async {
    final payload = await _request(
      (base) => _dio.post<Map<String, dynamic>>(
        '$base/api/v1/auth/refresh',
        data: {'refreshToken': refreshToken},
      ),
    );
    return _parse(() => MeloAuthTokens.fromJson(_map(payload['tokens'])));
  }

  Future<MeloAccount> me(String accessToken) async {
    final payload = await _request(
      (base) => _dio.get<Map<String, dynamic>>(
        '$base/api/v1/me',
        options: Options(headers: {'Authorization': 'Bearer $accessToken'}),
      ),
    );
    return _parse(() => MeloAccount.fromJson(_map(payload['user'])));
  }

  Future<MeloAccount> updateProfile({
    required String accessToken,
    String? displayName,
    String? signature,
    String? avatar,
  }) async {
    final payload = await _authorized(
      (base) => _dio.patch<Map<String, dynamic>>(
        '$base/api/v1/me',
        data: {
          'displayName': ?displayName,
          'signature': ?signature,
          'avatar': ?avatar,
        },
        options: _authOptions(accessToken),
      ),
    );
    return _parse(() => MeloAccount.fromJson(_map(payload['user'])));
  }

  Future<void> logout(String accessToken) async {
    await _request(
      (base) => _dio.post<Map<String, dynamic>>(
        '$base/api/v1/auth/logout',
        options: Options(headers: {'Authorization': 'Bearer $accessToken'}),
      ),
    );
  }

  Options _authOptions(String accessToken) {
    return Options(headers: {'Authorization': 'Bearer $accessToken'});
  }

  Future<Map<String, dynamic>> _authorized(
    Future<Response<Map<String, dynamic>>> Function(String base) send,
  ) {
    return _request(send);
  }

  Future<Map<String, dynamic>> _post(String path, Map<String, dynamic> data) {
    return _request(
      (base) => _dio.post<Map<String, dynamic>>(
        '$base$path',
        data: data,
        options: Options(headers: {'X-Device-Name': _deviceName}),
      ),
    );
  }

  Future<Map<String, dynamic>> _request(
    Future<Response<Map<String, dynamic>>> Function(String base) send,
  ) async {
    final base = AppConfig.meloServerBaseUrl;
    try {
      final response = await send(base);
      return response.data ?? const {};
    } on DioException catch (error) {
      throw _mapError(error);
    }
  }

  T _parse<T>(T Function() parse) {
    try {
      return parse();
    } on FormatException {
      throw const MeloException('INVALID_RESPONSE', '服务端返回的数据不完整');
    }
  }

  Map<String, dynamic> _map(Object? value) {
    if (value is Map<String, dynamic>) {
      return value;
    }
    if (value is Map) {
      return Map<String, dynamic>.from(value);
    }
    throw const FormatException('缺少对象字段');
  }

  MeloException _mapError(DioException error) {
    final data = error.response?.data;
    if (data is Map) {
      final payload = data['error'];
      if (payload is Map) {
        return MeloException(
          payload['code'] as String? ?? 'UNKNOWN',
          payload['message'] as String? ?? '请求 melo-server 失败',
        );
      }
    }
    if (error.response?.statusCode == 401) {
      return const MeloException('INVALID_SESSION', '登录状态已失效');
    }
    return MeloException('NETWORK_ERROR', error.message ?? '无法连接 melo-server');
  }

  String get _deviceName => 'Melo ${defaultTargetPlatform.name}';
}

final meloAuthApiProvider = Provider<MeloAuthApi>(
  (ref) => MeloAuthApi(ref.watch(dioProvider)),
);
