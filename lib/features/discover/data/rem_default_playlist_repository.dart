import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../../../core/network/dio_provider.dart';
import '../../search/data/search_models.dart';
import '../../search/data/search_platform.dart';
import 'recommendation/daily_recommendation_models.dart';

/// 默认歌单在详情页与保存到本地时使用的描述。
const remFallbackPlaylistDescription =
    '当你的历史收听歌曲数足够多时，我们将为你推荐一些你可能很久没听的歌曲，'
    '希望你有新的收获。目前数量不足，不过，我们制作了一份含有你可能喜欢歌曲的歌单。';

/// 新用户默认 REM 歌单。
///
/// 收听历史不足时由服务端下发一组精选歌曲，播放链路与普通歌曲完全一致：
/// 同样写入收听历史与统计，并参与后续的每日推荐计算。
class RemDefaultPlaylistRepository {
  RemDefaultPlaylistRepository(this._dio);

  final Dio _dio;

  /// 与服务端保持一致的单日上限。
  static const maxTracks = 10;

  Future<List<RecommendedTrack>> fetch() async {
    final base = AppConfig.meloServerBaseUrl;
    final response = await _dio.get<Map<String, dynamic>>(
      '$base/api/v1/discover/rem-defaults',
      options: fastJsonOptions(),
    );
    final rawItems = response.data?['items'];
    if (rawItems is! List) {
      return const [];
    }
    return parseTracks(rawItems);
  }

  /// 解析服务端下发的歌曲，忽略字段缺失、平台未知或重复的条目。
  static List<RecommendedTrack> parseTracks(List<dynamic> rawItems) {
    final tracks = <RecommendedTrack>[];
    final seen = <String>{};

    for (final raw in rawItems) {
      if (tracks.length >= maxTracks) {
        break;
      }
      if (raw is! Map) {
        continue;
      }

      final platform = SearchPlatform.fromServerKey(
        raw['platform']?.toString(),
      );
      if (platform == null || platform == SearchPlatform.podcast) {
        continue;
      }

      final trackId = raw['trackId']?.toString().trim() ?? '';
      final title = raw['title']?.toString().trim() ?? '';
      if (trackId.isEmpty || title.isEmpty) {
        continue;
      }

      final key = '${platform.name}:$trackId';
      if (!seen.add(key)) {
        continue;
      }

      final rawDurationMs = (raw['durationMs'] as num?)?.toInt() ?? 0;
      final coverUrl = raw['coverUrl']?.toString().trim() ?? '';
      tracks.add(
        RecommendedTrack(
          platform: platform,
          song: SearchSong(
            id: trackId,
            title: title,
            artist: raw['artist']?.toString().trim() ?? '',
            album: raw['album']?.toString().trim() ?? '',
            duration: Duration(
              milliseconds: rawDurationMs > 0 ? rawDurationMs : 0,
            ),
            coverUrl: coverUrl.isEmpty ? null : coverUrl,
            extras: _extras(raw['extras']),
          ),
          score: 0,
          reason: 'Melo 精选',
        ),
      );
    }

    return tracks;
  }

  static Map<String, dynamic> _extras(Object? raw) {
    if (raw is! Map) {
      return const {};
    }
    return {
      for (final entry in raw.entries)
        if (entry.key is String && entry.value != null)
          entry.key as String: entry.value,
    };
  }
}

final remDefaultPlaylistRepositoryProvider =
    Provider<RemDefaultPlaylistRepository>(
      (ref) => RemDefaultPlaylistRepository(ref.watch(dioProvider)),
    );

/// 默认歌单随服务端配置更新；应用回到前台时会失效并重新拉取。
///
/// 关闭 Riverpod 的自动重试：Dio 已对 GET 的超时与 5xx 重试一次，
/// 这里再叠加十次指数退避只会让兜底分支长时间停留在加载状态。
final remDefaultPlaylistProvider = FutureProvider<List<RecommendedTrack>>(
  (ref) => ref.watch(remDefaultPlaylistRepositoryProvider).fetch(),
  retry: (retryCount, error) => null,
);
