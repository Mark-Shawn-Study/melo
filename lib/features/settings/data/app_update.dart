import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/dio_provider.dart';
import '../../../core/config/app_config.dart';

/// melo-server 为某个客户端平台配置的最新版本。
class AppRelease {
  const AppRelease({
    required this.platform,
    required this.version,
    required this.downloadUrl,
    required this.notes,
    this.packageUrl,
    this.updatedAt,
  });

  final String platform;
  final String version;
  final String downloadUrl;
  final String notes;
  final String? packageUrl;
  final DateTime? updatedAt;

  /// 用于界面展示的版本号，缺少前导 v 时自动补上。
  String get displayVersion {
    final trimmed = version.trim();
    if (trimmed.isEmpty) {
      return trimmed;
    }
    return trimmed.startsWith('v') || trimmed.startsWith('V')
        ? trimmed
        : 'v$trimmed';
  }

  factory AppRelease.fromJson(Map<String, dynamic> json) {
    return AppRelease(
      platform: json['platform'] as String? ?? '',
      version: json['version'] as String? ?? '',
      downloadUrl: json['downloadUrl'] as String? ?? '',
      notes: json['notes'] as String? ?? '',
      packageUrl: json['packageUrl'] as String?,
      updatedAt: DateTime.tryParse(json['updatedAt'] as String? ?? ''),
    );
  }
}

/// 判断 [candidate] 是否比 [current] 更新。
///
/// 按点分数字段逐级比较，忽略前导 v、构建号（+）与预发布后缀（-）。
bool isNewerVersion(String candidate, String current) {
  final left = _versionParts(candidate);
  final right = _versionParts(current);
  final length = left.length > right.length ? left.length : right.length;
  for (var index = 0; index < length; index++) {
    final a = index < left.length ? left[index] : 0;
    final b = index < right.length ? right[index] : 0;
    if (a != b) {
      return a > b;
    }
  }
  return false;
}

List<int> _versionParts(String value) {
  final normalized = value.trim().replaceFirst(RegExp(r'^[vV]'), '');
  final core = normalized.split('+').first.split('-').first;
  return [
    for (final part in core.split('.'))
      int.tryParse(part.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0,
  ];
}

/// 检查更新的公开接口；不依赖登录态。
class AppUpdateApi {
  AppUpdateApi(this._dio);

  final Dio _dio;

  /// 返回当前平台的最新版本；服务端未配置或已停用时返回 null。
  Future<AppRelease?> fetchLatest(String platform) async {
    final base = AppConfig.meloServerBaseUrl;
    try {
      final response = await _dio.get<Map<String, dynamic>>(
        '$base/api/v1/app/latest',
        queryParameters: {'platform': platform},
      );
      final payload = response.data?['release'];
      if (payload is! Map) {
        return null;
      }
      return AppRelease.fromJson(Map<String, dynamic>.from(payload));
    } on DioException catch (error) {
      if (error.response?.statusCode == 404) {
        return null;
      }
      rethrow;
    }
  }
}

final appUpdateApiProvider = Provider<AppUpdateApi>(
  (ref) => AppUpdateApi(ref.watch(dioProvider)),
);
