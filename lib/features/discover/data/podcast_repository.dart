import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/network/dio_provider.dart';
import '../../../core/config/app_config.dart';
import '../../../core/storage/preferences_provider.dart';
import 'podcast_models.dart';

class PodcastException implements Exception {
  const PodcastException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// 公开播客接口：今日节目与历史列表。
class PodcastRepository {
  PodcastRepository(this._dio);

  final Dio _dio;

  Future<PodcastEpisode?> fetchToday() async {
    final base = AppConfig.meloServerBaseUrl;
    try {
      final response = await _dio.get<Map<String, dynamic>>(
        '$base/api/v1/podcasts/today',
        options: fastJsonOptions(receiveTimeout: const Duration(seconds: 6)),
      );
      final payload = response.data?['podcast'];
      if (payload is! Map) {
        throw const PodcastException('服务端返回的数据不完整');
      }
      return PodcastEpisode.fromJson(Map<String, dynamic>.from(payload));
    } on DioException catch (error) {
      // 当天还没有发布播客时按空结果处理。
      if (error.response?.statusCode == 404) {
        return null;
      }
      throw PodcastException(_message(error));
    } on FormatException {
      throw const PodcastException('服务端返回的数据不完整');
    }
  }

  Future<PodcastPage> fetchHistory({int limit = 20, String? before}) async {
    final base = AppConfig.meloServerBaseUrl;
    try {
      final response = await _dio.get<Map<String, dynamic>>(
        '$base/api/v1/podcasts',
        queryParameters: {
          'limit': limit,
          if (before != null && before.isNotEmpty) 'before': before,
        },
        options: fastJsonOptions(receiveTimeout: const Duration(seconds: 8)),
      );
      final data = response.data ?? const <String, dynamic>{};
      final rawItems = data['items'];
      final items = <PodcastEpisode>[];
      if (rawItems is List) {
        for (final item in rawItems.whereType<Map>()) {
          final episode = PodcastEpisode.fromJson(
            Map<String, dynamic>.from(item),
          );
          if (episode.id.isNotEmpty) {
            items.add(episode);
          }
        }
      }
      final nextBefore = data['nextBefore'];
      return PodcastPage(
        items: items,
        nextBefore: nextBefore is String && nextBefore.isNotEmpty
            ? nextBefore
            : null,
      );
    } on DioException catch (error) {
      throw PodcastException(_message(error));
    } on FormatException {
      throw const PodcastException('服务端返回的数据不完整');
    }
  }

  String _message(DioException error) {
    final data = error.response?.data;
    if (data is Map) {
      final payload = data['error'];
      if (payload is Map) {
        return payload['message'] as String? ?? '无法获取播客内容';
      }
    }
    return error.message ?? '无法连接 melo-server';
  }
}

final podcastRepositoryProvider = Provider<PodcastRepository>((ref) {
  return PodcastRepository(ref.watch(dioProvider));
});

/// 今日播客的本地缓存；按日期失效，避免把昨天的节目当成今天。
class PodcastTodayCacheEntry {
  const PodcastTodayCacheEntry(this.episode);

  final PodcastEpisode? episode;
}

class PodcastTodayCache {
  const PodcastTodayCache(this._preferences);

  static const storageKey = 'podcast_today_v1';

  /// 本地缓存读取的安全上限，避免存储异常时阻塞首屏。
  static const _readTimeout = Duration(milliseconds: 300);

  final SharedPreferencesAsync? _preferences;

  Future<PodcastTodayCacheEntry?> read() async {
    final preferences = _preferences;
    if (preferences == null) {
      return null;
    }
    try {
      final raw = await preferences.getString(storageKey).timeout(_readTimeout);
      if (raw == null || raw.isEmpty) {
        return null;
      }
      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        return null;
      }
      final data = Map<String, dynamic>.from(decoded);
      if (data['date'] != _dateKey(DateTime.now())) {
        return null;
      }
      final podcast = data['podcast'];
      if (podcast is! Map) {
        // 当天已确认没有播客，缓存 null 避免重复等待网络。
        return const PodcastTodayCacheEntry(null);
      }
      return PodcastTodayCacheEntry(
        PodcastEpisode.fromJson(Map<String, dynamic>.from(podcast)),
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> write(PodcastEpisode? episode) async {
    final preferences = _preferences;
    if (preferences == null) {
      return;
    }
    try {
      await preferences.setString(
        storageKey,
        jsonEncode({
          'date': _dateKey(DateTime.now()),
          'podcast': episode?.toJson(),
        }),
      );
    } catch (_) {
      // 缓存失败不影响本次展示。
    }
  }

  static String _dateKey(DateTime time) =>
      '${time.year}-${time.month}-${time.day}';
}

final podcastTodayCacheProvider = Provider<PodcastTodayCache>((ref) {
  SharedPreferencesAsync? preferences;
  try {
    preferences = ref.watch(preferencesProvider);
  } catch (_) {
    // 测试或平台插件不可用时退化为无缓存，不阻塞播客卡片。
  }
  return PodcastTodayCache(preferences);
});

/// 今日播客：有当天缓存时立即展示，再在后台静默刷新。
class TodayPodcastController extends AsyncNotifier<PodcastEpisode?> {
  var _generation = 0;
  var _disposed = false;

  @override
  Future<PodcastEpisode?> build() async {
    _disposed = false;
    final generation = ++_generation;
    ref.onDispose(() => _disposed = true);

    final cache = ref.watch(podcastTodayCacheProvider);
    final repository = ref.watch(podcastRepositoryProvider);
    final cached = await cache.read();
    if (cached != null) {
      unawaited(_refresh(repository, cache, generation));
      return cached.episode;
    }

    final episode = await repository.fetchToday();
    unawaited(cache.write(episode));
    return episode;
  }

  Future<void> _refresh(
    PodcastRepository repository,
    PodcastTodayCache cache,
    int generation,
  ) async {
    // 让 build 先把缓存状态提交出去，再在后台静默刷新。
    await Future<void>.delayed(Duration.zero);
    if (_disposed || generation != _generation) {
      return;
    }
    try {
      final episode = await repository.fetchToday();
      unawaited(cache.write(episode));
      if (_disposed || generation != _generation) {
        return;
      }
      state = AsyncData(episode);
    } catch (_) {
      // 保留缓存内容，不用网络错误覆盖已有节目。
    }
  }
}

final todayPodcastProvider =
    AsyncNotifierProvider<TodayPodcastController, PodcastEpisode?>(
      TodayPodcastController.new,
    );

class PodcastHistoryState {
  const PodcastHistoryState({
    this.items = const [],
    this.loaded = false,
    this.loading = false,
    this.loadingMore = false,
    this.nextBefore,
    this.error,
  });

  final List<PodcastEpisode> items;
  final bool loaded;
  final bool loading;
  final bool loadingMore;
  final String? nextBefore;
  final String? error;

  bool get hasMore => nextBefore != null;
}

/// 播客历史的分页加载状态。
class PodcastHistoryController extends Notifier<PodcastHistoryState> {
  static const pageSize = 20;

  @override
  PodcastHistoryState build() => const PodcastHistoryState();

  Future<void> ensureLoaded() async {
    if (state.loaded || state.loading) {
      return;
    }
    await refresh();
  }

  Future<void> refresh() async {
    if (state.loading) {
      return;
    }
    state = PodcastHistoryState(
      items: state.items,
      loaded: state.loaded,
      loading: true,
    );
    try {
      final page = await ref
          .read(podcastRepositoryProvider)
          .fetchHistory(limit: pageSize);
      state = PodcastHistoryState(
        items: page.items,
        loaded: true,
        nextBefore: page.nextBefore,
      );
    } catch (error) {
      state = PodcastHistoryState(
        items: state.items,
        loaded: true,
        error: _messageOf(error),
      );
    }
  }

  Future<void> loadMore() async {
    final before = state.nextBefore;
    if (before == null || state.loading || state.loadingMore) {
      return;
    }
    state = PodcastHistoryState(
      items: state.items,
      loaded: true,
      loadingMore: true,
      nextBefore: before,
    );
    try {
      final page = await ref
          .read(podcastRepositoryProvider)
          .fetchHistory(limit: pageSize, before: before);
      state = PodcastHistoryState(
        items: [...state.items, ...page.items],
        loaded: true,
        nextBefore: page.nextBefore,
      );
    } catch (error) {
      state = PodcastHistoryState(
        items: state.items,
        loaded: true,
        nextBefore: before,
        error: _messageOf(error),
      );
    }
  }

  String _messageOf(Object error) {
    return error is PodcastException ? error.message : '播客加载失败，请稍后重试';
  }
}

final podcastHistoryControllerProvider =
    NotifierProvider<PodcastHistoryController, PodcastHistoryState>(
      PodcastHistoryController.new,
    );
