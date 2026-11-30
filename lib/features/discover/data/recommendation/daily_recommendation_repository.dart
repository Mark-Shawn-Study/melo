import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../core/storage/preferences_provider.dart';
import 'daily_recommendation_models.dart';

/// 每日推荐的本地持久化。
///
/// 保留最近 7 天的结果：当天结果用于保证推送稳定，历史结果用于避免
/// 连续几天推荐同一批歌曲。
class DailyRecommendationRepository {
  DailyRecommendationRepository(this._prefs);

  final SharedPreferencesAsync _prefs;

  static const storageKey = 'daily_recommend_v1';
  static const fallbackDateStorageKey = 'daily_recommend_fallback_date_v1';
  static const maxDays = 7;

  /// 最近一次展示默认歌单的日期键；用于当天保持默认歌单，次日再恢复生成。
  Future<String?> fallbackDateKey() => _prefs.getString(fallbackDateStorageKey);

  Future<void> markFallbackUsed(String dateKey) =>
      _prefs.setString(fallbackDateStorageKey, dateKey);

  /// 最近一次读取的结果。推荐 provider 会被历史/收藏/歌单变更反复触发，
  /// 命中内存后就不必每次都重新解码整份 JSON。
  List<DailyRecommendation>? _cached;

  Future<List<DailyRecommendation>> load() async {
    final cached = _cached;
    if (cached != null) {
      return cached;
    }

    final raw = await _prefs.getString(storageKey);
    if (raw == null || raw.isEmpty) {
      return _cached = const [];
    }

    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        return _cached = const [];
      }
      final rawDays = decoded['days'];
      if (rawDays is! List) {
        return _cached = const [];
      }

      final days = <DailyRecommendation>[];
      for (final item in rawDays) {
        final day = DailyRecommendation.fromJson(item);
        if (day != null && day.tracks.isNotEmpty) {
          days.add(day);
        }
      }
      days.sort((a, b) => b.generatedAt.compareTo(a.generatedAt));
      return _cached = days;
    } catch (_) {
      return _cached = const [];
    }
  }

  Future<void> save(List<DailyRecommendation> days) async {
    final byDate = <String, DailyRecommendation>{};
    final sorted = [...days]
      ..sort((a, b) => b.generatedAt.compareTo(a.generatedAt));
    for (final day in sorted) {
      if (day.tracks.isEmpty) {
        continue;
      }
      byDate.putIfAbsent(day.dateKey, () => day);
      if (byDate.length >= maxDays) {
        break;
      }
    }

    await _prefs.setString(
      storageKey,
      jsonEncode({
        'version': 1,
        'days': [for (final day in byDate.values) day.toJson()],
      }),
    );
    _cached = byDate.values.toList()
      ..sort((a, b) => b.generatedAt.compareTo(a.generatedAt));
  }
}

final dailyRecommendationRepositoryProvider =
    Provider<DailyRecommendationRepository>(
      (ref) => DailyRecommendationRepository(ref.watch(preferencesProvider)),
    );
