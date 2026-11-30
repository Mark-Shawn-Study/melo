import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../logging/app_logger.dart';

part 'dio_provider.g.dart';

/// 小型 JSON 请求的短超时配置，避免服务不可达时长时间等待。
Options fastJsonOptions({
  Duration receiveTimeout = const Duration(seconds: 6),
}) {
  return Options(receiveTimeout: receiveTimeout);
}

@Riverpod(keepAlive: true)
Dio dio(Ref ref) {
  final dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 8),
      receiveTimeout: const Duration(seconds: 15),
      headers: const {'Accept': 'application/json'},
    ),
  );

  dio.interceptors.add(_RetryInterceptor(dio));

  if (kDebugMode) {
    dio.interceptors.add(_TimingInterceptor());
    dio.interceptors.add(
      LogInterceptor(
        requestBody: true,
        responseBody: false,
        logPrint: (object) => appLogger.d(object),
      ),
    );
  }

  return dio;
}

/// Debug 下的网络耗时日志：路径、状态、耗时与响应字节数。
class _TimingInterceptor extends Interceptor {
  static const _startedKey = 'melo_request_started_us';

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    options.extra[_startedKey] = DateTime.now().microsecondsSinceEpoch;
    handler.next(options);
  }

  @override
  void onResponse(
    Response<dynamic> response,
    ResponseInterceptorHandler handler,
  ) {
    _log(
      response.requestOptions,
      response.statusCode,
      response.headers.value(Headers.contentLengthHeader),
    );
    handler.next(response);
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    _log(
      err.requestOptions,
      err.response?.statusCode,
      err.response?.headers.value(Headers.contentLengthHeader),
      type: err.type,
    );
    handler.next(err);
  }

  void _log(
    RequestOptions options,
    int? status,
    String? contentLength, {
    DioExceptionType? type,
  }) {
    final started = options.extra[_startedKey];
    final elapsedMs = started is int
        ? (DateTime.now().microsecondsSinceEpoch - started) ~/ 1000
        : null;
    final suffix = type == null ? '' : ' ${type.name}';
    appLogger.d(
      'HTTP ${options.method} ${options.uri.path} '
      '${status ?? '-'} ${elapsedMs ?? '-'}ms '
      '${contentLength ?? '-'}B$suffix',
    );
  }
}

/// 对幂等 GET 的超时与 5xx 做一次带抖动的重试，避免瞬时抖动直接变成错误页。
class _RetryInterceptor extends Interceptor {
  _RetryInterceptor(this._dio);

  final Dio _dio;

  static const _maxRetries = 1;
  static const _retryDelay = Duration(milliseconds: 260);

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    if (!_shouldRetry(err)) {
      handler.next(err);
      return;
    }
    unawaited(_retry(err, handler));
  }

  Future<void> _retry(DioException err, ErrorInterceptorHandler handler) async {
    final options = err.requestOptions;
    options.extra['melo_retry_count'] =
        (options.extra['melo_retry_count'] as int? ?? 0) + 1;

    await Future<void>.delayed(_retryDelay);
    try {
      final response = await _dio.fetch<dynamic>(options);
      handler.resolve(response);
    } on DioException catch (error) {
      handler.next(error);
    } catch (_) {
      handler.next(err);
    }
  }

  bool _shouldRetry(DioException err) {
    final options = err.requestOptions;
    if (options.method.toUpperCase() != 'GET') {
      return false;
    }
    if (CancelToken.isCancel(err)) {
      return false;
    }
    if ((options.extra['melo_retry_count'] as int? ?? 0) >= _maxRetries) {
      return false;
    }
    final status = err.response?.statusCode;
    return err.type == DioExceptionType.connectionTimeout ||
        err.type == DioExceptionType.receiveTimeout ||
        err.type == DioExceptionType.sendTimeout ||
        status == 502 ||
        status == 503 ||
        status == 504;
  }
}
