import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/logging/app_logger.dart';
import '../history/listening_history_controller.dart';
import '../library/data/library_codec.dart';
import '../library/favorites_controller.dart';
import '../library/playlists_controller.dart';
import 'data/recommendation/daily_recommendation_engine.dart';
import 'data/recommendation/daily_recommendation_models.dart';
import 'data/recommendation/daily_recommendation_repository.dart';
import 'data/recommendation/listening_taste_profile.dart';
import 'data/rem_default_playlist_repository.dart';

/// 每天一份「你的 REM」。
///
/// 当天已生成且已填满预期数量时直接复用，保证推送稳定；若当天结果还没
/// 填满而收听历史又增加了，则补生成一次，避免新用户一开始只看到少量歌。
/// 最近 7 天的结果用于抑制连续重复推荐。收听历史不足时改用服务端下发的
/// 默认 REM 歌单，保证新用户也有内容可回顾。
///
/// 当天一旦用上默认歌单，即使之后历史达标也不中途切换，保持到当天结束；
/// 次日历史达标后再正常生成当天的推荐。
final dailyRecommendationProvider = FutureProvider<DailyRecommendation?>((
  ref,
) async {
  final history = ref.watch(listeningHistoryControllerProvider);
  final favorites = ref.watch(favoritesControllerProvider);
  final playlists = ref.watch(playlistsControllerProvider);
  if (!history.loaded || !favorites.loaded || !playlists.loaded) {
    return null;
  }

  final now = DateTime.now();
  final todayKey = dailyRecommendationDateKey(now);
  final expectedCount = DailyRecommendationEngine.limitForHistory(
    history.entries.length,
  );
  final repository = ref.watch(dailyRecommendationRepositoryProvider);

  String? fallbackDayKey;
  try {
    fallbackDayKey = await repository.fallbackDateKey();
  } catch (error, stackTrace) {
    appLogger.e('读取默认 REM 歌单日期失败', error: error, stackTrace: stackTrace);
  }

  if (expectedCount == 0 || fallbackDayKey == todayKey) {
    // 历史不足，或当天已经展示过默认歌单：保持默认内容，
    // 不在同一天中途切换成生成的推荐。
    final fallback = await _loadDefaultPlaylist(ref);
    if (fallback != null && fallback.isNotEmpty) {
      if (fallbackDayKey != todayKey) {
        try {
          await repository.markFallbackUsed(todayKey);
        } catch (error, stackTrace) {
          appLogger.e('记录默认 REM 歌单日期失败', error: error, stackTrace: stackTrace);
        }
      }
      return DailyRecommendation(
        generatedAt: now,
        tracks: fallback,
        isFallback: true,
      );
    }

    if (expectedCount == 0) {
      return null;
    }
    // 历史已经达标，只是当天沿用的默认歌单暂时不可用：
    // 继续用本地历史生成，避免有历史却看不到任何推荐。
  }

  final recentDays = await _loadRecentDays(repository);

  for (final day in recentDays) {
    if (day.dateKey == todayKey &&
        day.tracks.length >= expectedCount &&
        day.tracks.isNotEmpty) {
      return day;
    }
  }

  final stopwatch = Stopwatch()..start();
  final profile = buildListeningTasteProfile(
    entries: history.entries,
    favoriteKeys: {for (final song in favorites.songs) librarySongKey(song)},
    playlistKeys: {
      for (final playlist in playlists.playlists)
        for (final song in playlist.songs) librarySongKey(song),
    },
  );
  final recommendation = const DailyRecommendationEngine().recommend(
    entries: history.entries,
    profile: profile,
    now: now,
    limit: expectedCount,
    recentDays: recentDays,
  );
  if (recommendation.tracks.isEmpty) {
    return null;
  }

  try {
    await repository.save([recommendation, ...recentDays]);
  } catch (error, stackTrace) {
    appLogger.e('保存每日推荐失败', error: error, stackTrace: stackTrace);
  }

  stopwatch.stop();
  appLogger.i(
    '每日推荐生成：历史 ${history.entries.length} 首，'
    '推荐 ${recommendation.tracks.length} 首，'
    '耗时 ${stopwatch.elapsedMilliseconds}ms',
  );
  return recommendation;
});

/// 加载新用户默认 REM 歌单；失败时返回 null，由调用方决定降级策略。
Future<List<RecommendedTrack>?> _loadDefaultPlaylist(Ref ref) async {
  try {
    return await ref.read(remDefaultPlaylistProvider.future);
  } catch (error, stackTrace) {
    // 默认歌单只是兜底内容，加载失败不应阻断当天的本地推荐生成。
    appLogger.e('加载默认 REM 歌单失败', error: error, stackTrace: stackTrace);
    return null;
  }
}

/// 读取最近几天的推荐结果。
///
/// 这份记录只用于抑制连续重复推荐，属于锦上添花的数据；本地缓存损坏或
/// 类型不兼容时不应阻断当天的推荐生成，否则栏目会一直停在「暂时失联」。
Future<List<DailyRecommendation>> _loadRecentDays(
  DailyRecommendationRepository repository,
) async {
  try {
    return await repository.load();
  } catch (error, stackTrace) {
    appLogger.e('读取最近每日推荐失败', error: error, stackTrace: stackTrace);
    return const [];
  }
}

/// 应用在前台时静默预生成当天推荐，避免只有打开发现页才开始计算。
final dailyRecommendationPrewarmProvider = Provider<void>((ref) {
  ref.listen(dailyRecommendationProvider, (previous, next) {});
});
