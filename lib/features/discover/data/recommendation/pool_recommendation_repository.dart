import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/network/dio_provider.dart';
import '../../../../core/config/app_config.dart';
import '../../../auth/melo_auth_controller.dart';
import '../../../../core/errors/melo_exception.dart';
import '../../../search/data/search_models.dart';
import '../../../search/data/search_platform.dart';
import 'pool_recommendation.dart';

typedef AccessTokenProvider = Future<String?> Function();

/// 某首歌在共享歌曲池中的推荐状态。
typedef PoolRecommendationStatus = ({bool recommended, bool mine, String? id});

/// 歌曲池接口：随机取歌与用户推荐。
class PoolRecommendationRepository {
  PoolRecommendationRepository(this._dio, this._accessToken);

  final Dio _dio;
  final AccessTokenProvider _accessToken;

  /// 随机获取一首其他人推荐的歌曲；歌曲池为空时返回 null。
  Future<PoolRecommendation?> random({Set<String> exclude = const {}}) async {
    final token = await _token();
    final base = AppConfig.meloServerBaseUrl;
    final excludes = exclude.where((key) => key.isNotEmpty).take(50).toList();

    try {
      final response = await _dio.get<Map<String, dynamic>>(
        '$base/api/v1/recommendations/random',
        queryParameters: {
          if (excludes.isNotEmpty) 'exclude': excludes.join(','),
        },
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      );
      final payload = response.data?['recommendation'];
      if (payload is! Map) {
        throw const MeloException('INVALID_RESPONSE', '服务端返回的数据不完整');
      }
      return PoolRecommendation.fromJson(Map<String, dynamic>.from(payload));
    } on DioException catch (error) {
      // 歌曲池没有其他人的推荐时按空结果处理。
      if (error.response?.statusCode == 404) {
        return null;
      }
      throw _mapError(error);
    } on FormatException {
      throw const MeloException('INVALID_RESPONSE', '服务端返回的数据不完整');
    }
  }

  /// 查询某首歌当前是否已被推荐到歌曲池。
  ///
  /// 歌曲以「平台 + 曲目 id」标识，池里只保留一条有效推荐；
  /// [id] 为推荐记录 id，仅当推荐存在时返回，用于删除自己的推荐。
  Future<PoolRecommendationStatus> status({
    required SearchPlatform platform,
    required String trackId,
  }) async {
    final token = await _token();
    final base = AppConfig.meloServerBaseUrl;
    try {
      final response = await _dio.get<Map<String, dynamic>>(
        '$base/api/v1/recommendations/status',
        queryParameters: {'platform': platform.serverKey, 'trackId': trackId},
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      );
      final data = response.data;
      final id = (data?['id'] as String? ?? '').trim();
      return (
        recommended: data?['recommended'] == true,
        mine: data?['mine'] == true,
        id: id.isEmpty ? null : id,
      );
    } on DioException catch (error) {
      throw _mapError(error);
    }
  }

  /// 当前账号发布的推荐，按推荐时间倒序分页。
  Future<({List<PoolRecommendation> items, String? nextCursor})> mine({
    String? cursor,
    int limit = 30,
  }) async {
    final token = await _token();
    final base = AppConfig.meloServerBaseUrl;
    try {
      final response = await _dio.get<Map<String, dynamic>>(
        '$base/api/v1/recommendations/mine',
        queryParameters: {
          'limit': limit,
          if (cursor != null && cursor.isNotEmpty) 'cursor': cursor,
        },
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      );
      final rawItems = response.data?['items'];
      if (rawItems is! List) {
        throw const MeloException('INVALID_RESPONSE', '服务端返回的数据不完整');
      }
      final items = <PoolRecommendation>[];
      for (final raw in rawItems) {
        if (raw is Map) {
          items.add(
            PoolRecommendation.fromJson(Map<String, dynamic>.from(raw)),
          );
        }
      }
      final nextCursor = (response.data?['nextCursor'] as String? ?? '').trim();
      return (items: items, nextCursor: nextCursor.isEmpty ? null : nextCursor);
    } on DioException catch (error) {
      throw _mapError(error);
    } on FormatException {
      throw const MeloException('INVALID_RESPONSE', '服务端返回的数据不完整');
    }
  }

  /// 删除自己发布的一条推荐。
  Future<void> delete(String id) async {
    final token = await _token();
    final base = AppConfig.meloServerBaseUrl;
    try {
      await _dio.delete<Map<String, dynamic>>(
        '$base/api/v1/recommendations/${Uri.encodeComponent(id)}',
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      );
    } on DioException catch (error) {
      throw _mapError(error);
    }
  }

  /// 把一首歌推荐到共享歌曲池。
  Future<PoolRecommendation> recommend({
    required SearchPlatform platform,
    required SearchSong song,
  }) async {
    final token = await _token();
    final base = AppConfig.meloServerBaseUrl;
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        '$base/api/v1/recommendations',
        data: {
          'platform': platform.serverKey,
          'trackId': song.id,
          'title': song.title,
          'artist': song.artist,
          'album': song.album,
          'coverUrl': song.coverUrl ?? '',
          'durationMs': song.duration.inMilliseconds,
          'extras': song.extras,
        },
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      );
      final payload = response.data?['recommendation'];
      if (payload is! Map) {
        throw const MeloException('INVALID_RESPONSE', '服务端返回的数据不完整');
      }
      return PoolRecommendation.fromJson(Map<String, dynamic>.from(payload));
    } on DioException catch (error) {
      throw _mapError(error);
    } on FormatException {
      throw const MeloException('INVALID_RESPONSE', '服务端返回的数据不完整');
    }
  }

  Future<String> _token() async {
    final token = await _accessToken();
    if (token == null) {
      throw const MeloException('UNAUTHORIZED', '请先登录 Melo 账号');
    }
    return token;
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
}

final poolRecommendationRepositoryProvider =
    Provider<PoolRecommendationRepository>((ref) {
      return PoolRecommendationRepository(
        ref.watch(dioProvider),
        () => ref.read(meloAuthControllerProvider.notifier).freshAccessToken(),
      );
    });
