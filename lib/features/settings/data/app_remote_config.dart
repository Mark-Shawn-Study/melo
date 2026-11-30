import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/dio_provider.dart';
import '../../../core/config/app_config.dart';

/// melo-server 下发的内容配置：分享文案与捐赠收款图片。
class AppRemoteConfig {
  const AppRemoteConfig({
    required this.shareText,
    required this.donationImageUrl,
  });

  const AppRemoteConfig.empty() : shareText = '', donationImageUrl = '';

  final String shareText;
  final String donationImageUrl;

  factory AppRemoteConfig.fromJson(Map<String, dynamic> json) {
    return AppRemoteConfig(
      shareText: json['shareText'] as String? ?? '',
      donationImageUrl: json['donationImageUrl'] as String? ?? '',
    );
  }
}

/// 客户端通用配置的公开接口；不依赖登录态。
class AppRemoteConfigApi {
  AppRemoteConfigApi(this._dio);

  final Dio _dio;

  Future<AppRemoteConfig> fetch() async {
    final base = AppConfig.meloServerBaseUrl;
    final response = await _dio.get<Map<String, dynamic>>(
      '$base/api/v1/app/config',
    );
    final payload = response.data?['config'];
    if (payload is! Map) {
      return const AppRemoteConfig.empty();
    }
    return AppRemoteConfig.fromJson(Map<String, dynamic>.from(payload));
  }
}

final appRemoteConfigApiProvider = Provider<AppRemoteConfigApi>(
  (ref) => AppRemoteConfigApi(ref.watch(dioProvider)),
);
