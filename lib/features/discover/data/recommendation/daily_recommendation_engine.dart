import 'dart:math' as math;

import '../../../history/data/listening_history_entry.dart';
import 'daily_recommendation_models.dart';
import 'listening_taste_profile.dart';

/// 「你的 REM」每日推荐算法。
///
/// 候选池只包含用户收听历史中的歌曲，不引入站外新歌；按
/// 「曾经喜欢 × 久未播放 × 口味匹配」综合排序，并做歌手去重与近几日
/// 重复推荐抑制，保证每天推出来的是一组值得重温的歌。
class DailyRecommendationEngine {
  const DailyRecommendationEngine();

  /// 单日最多推荐数量。
  static const int maxLimit = 10;

  /// 历史歌曲太少时不生成推荐，避免把仅有的几首歌反复推给用户。
  static const int minHistoryTracks = 8;

  /// 历史达到该数量时开始推荐第一首歌。
  static const int _firstRecommendationTracks = 20;

  /// 历史达到该数量时推荐数达到上限。
  static const int _saturatedHistoryTracks = 200;

  /// 回顾数量随历史规模按对数曲线增长。
  ///
  /// 20 首推荐 1 首，50 首约 5 首，200 首达到上限 10 首；前期增长较快，
  /// 后期逐渐饱和，避免大曲库用户每天收到过长的推荐列表。
  static int limitForHistory(int historyCount) {
    if (historyCount < minHistoryTracks) {
      return 0;
    }
    final progress =
        math.log(historyCount / _firstRecommendationTracks) /
        math.log(_saturatedHistoryTracks / _firstRecommendationTracks);
    final count = (1 + (maxLimit - 1) * progress).round();
    return math.max(1, math.min(maxLimit, count));
  }

  /// 久未播放的饱和尺度：约 18 天达到 63%，50 天接近 94%。
  static const double _dormancyScaleDays = 18;

  /// 一天内刚听过的歌在候选充足时直接排除。
  static const double _cooldownDays = 1;

  /// 最近几天内推荐过的歌会被降权。
  static const int _fatigueWindowDays = 3;

  DailyRecommendation recommend({
    required List<ListeningHistoryEntry> entries,
    required ListeningTasteProfile profile,
    required DateTime now,
    int? limit,
    List<DailyRecommendation> recentDays = const [],
  }) {
    final effectiveLimit = limit ?? limitForHistory(entries.length);
    if (entries.isEmpty || effectiveLimit <= 0) {
      return DailyRecommendation(generatedAt: now, tracks: const []);
    }

    final dateKey = dailyRecommendationDateKey(now);
    final pool = _candidatePool(entries, now, effectiveLimit);
    final maxPlays = pool.fold<int>(
      1,
      (current, entry) => math.max(current, math.max(1, entry.playCount)),
    );
    final fatigue = _fatigueCounts(recentDays, now, dateKey);

    final scored = <_ScoredEntry>[];
    for (final entry in pool) {
      final daysSincePlay = _daysSince(entry.playedAt, now);
      final hourMatch = _hourSimilarity(entry.playedAt.hour, now.hour);
      scored.add(
        _ScoredEntry(
          entry: entry,
          daysSincePlay: daysSincePlay,
          hourMatch: hourMatch,
          score: _score(
            entry: entry,
            profile: profile,
            now: now,
            maxPlays: maxPlays,
            daysSincePlay: daysSincePlay,
            hourMatch: hourMatch,
            fatigueCount: fatigue[entry.key] ?? 0,
            dateKey: dateKey,
          ),
        ),
      );
    }
    scored.sort((a, b) => b.score.compareTo(a.score));

    var selected = _select(scored, effectiveLimit, maxPerArtist: 1);
    if (selected.length < effectiveLimit) {
      selected = _select(scored, effectiveLimit, maxPerArtist: 2);
    }
    if (selected.length < effectiveLimit) {
      selected = _select(scored, effectiveLimit, maxPerArtist: effectiveLimit);
    }

    return DailyRecommendation(
      generatedAt: now,
      tracks: [
        for (final item in selected)
          RecommendedTrack(
            platform: item.entry.platform,
            song: item.entry.song,
            score: item.score,
            reason: _reasonFor(item, profile, now),
          ),
      ],
    );
  }

  /// 优先排除最近一天内听过的歌；候选不足 [limit] 时放宽，保证有内容可推。
  List<ListeningHistoryEntry> _candidatePool(
    List<ListeningHistoryEntry> entries,
    DateTime now,
    int limit,
  ) {
    final rested = [
      for (final entry in entries)
        if (_daysSince(entry.playedAt, now) >= _cooldownDays) entry,
    ];
    return rested.length >= limit ? rested : entries;
  }

  double _score({
    required ListeningHistoryEntry entry,
    required ListeningTasteProfile profile,
    required DateTime now,
    required int maxPlays,
    required double daysSincePlay,
    required double hourMatch,
    required int fatigueCount,
    required String dateKey,
  }) {
    final playsScore = math.log(1 + entry.playCount) / math.log(1 + maxPlays);
    final quality = playsScore * (0.55 + 0.45 * entry.completionRate);
    final dormancy = 1 - math.exp(-daysSincePlay / _dormancyScaleDays);
    final artist = profile.artistWeight(entry.song.artist);
    final album = profile.albumWeight(entry.song.album);
    final library = profile.isFavorite(entry.key)
        ? 1.0
        : (profile.isInPlaylist(entry.key) ? 0.6 : 0.0);
    final tenureDays = _daysSince(entry.firstPlayedAtOrPlayedAt, now);
    final tenure = 1 - math.exp(-tenureDays / 90);
    final skipFactor = 1 - 0.45 * entry.skipRate;
    final fatigueFactor = math.max(0.45, 1 - 0.2 * fatigueCount);
    final recentGate = daysSincePlay < 2 ? 0.5 : 1.0;

    final base =
        0.36 * quality +
        0.28 * dormancy +
        0.14 * library +
        0.10 * artist +
        0.06 * album +
        0.03 * hourMatch +
        0.03 * tenure;

    // 同一天内保持稳定，不同天之间用日期种子打散同分候选。
    final jitter = (_stableHash('${entry.key}|$dateKey') % 1000) / 1000 * 0.01;
    return base * skipFactor * fatigueFactor * recentGate + jitter;
  }

  /// 贪心选择并限制同一歌手的数量，避免推荐列表被一个人占满。
  List<_ScoredEntry> _select(
    List<_ScoredEntry> scored,
    int limit, {
    required int maxPerArtist,
  }) {
    final selected = <_ScoredEntry>[];
    final perArtist = <String, int>{};
    for (final item in scored) {
      if (selected.length >= limit) {
        break;
      }
      final artist = _primaryArtist(item.entry.song.artist);
      final count = perArtist[artist] ?? 0;
      if (count >= maxPerArtist) {
        continue;
      }
      selected.add(item);
      perArtist[artist] = count + 1;
    }
    return selected;
  }

  String _reasonFor(
    _ScoredEntry item,
    ListeningTasteProfile profile,
    DateTime now,
  ) {
    final entry = item.entry;
    final days = item.daysSincePlay;

    if (profile.isFavorite(entry.key) && days >= 14) {
      return '收藏里的旧爱';
    }
    final tenureDays = _daysSince(entry.firstPlayedAtOrPlayedAt, now);
    if (tenureDays >= 120 && days >= 30) {
      return '陪伴已久';
    }
    if (days >= 45) {
      return '很久没听';
    }
    if (days >= 14) {
      return '久未播放';
    }
    if (entry.completionRate >= 0.8 && entry.playCount >= 5) {
      return '百听不厌';
    }
    if (profile.isInPlaylist(entry.key)) {
      return '歌单里的遗珠';
    }
    if (item.hourMatch >= 0.92 && days >= 3) {
      return '${_periodLabel(now.hour)}的熟悉声音';
    }
    return '值得重温';
  }

  /// 统计最近几天推荐过的歌曲次数；当天已生成的结果不参与。
  Map<String, int> _fatigueCounts(
    List<DailyRecommendation> recentDays,
    DateTime now,
    String todayKey,
  ) {
    final counts = <String, int>{};
    for (final day in recentDays) {
      if (day.dateKey == todayKey) {
        continue;
      }
      if (_daysSince(day.generatedAt, now) > _fatigueWindowDays) {
        continue;
      }
      for (final key in day.trackKeys) {
        counts[key] = (counts[key] ?? 0) + 1;
      }
    }
    return counts;
  }

  double _daysSince(DateTime time, DateTime now) {
    final minutes = now.difference(time).inMinutes;
    return minutes <= 0 ? 0 : minutes / Duration.minutesPerDay;
  }

  /// 一天中两点之间的相似度，0–1；越接近同一时段越高。
  double _hourSimilarity(int a, int b) {
    final diff = (a - b).abs();
    final circular = math.min(diff, 24 - diff);
    return 1 - circular / 12;
  }

  String _primaryArtist(String artist) {
    for (final name in splitArtistNames(artist)) {
      return name;
    }
    return '';
  }

  String _periodLabel(int hour) {
    if (hour >= 5 && hour < 9) {
      return '清晨';
    }
    if (hour < 12) {
      return '上午';
    }
    if (hour < 14) {
      return '午后';
    }
    if (hour < 18) {
      return '下午';
    }
    if (hour < 23) {
      return '夜晚';
    }
    return '深夜';
  }

  /// FNV-1a，避免依赖 String.hashCode 的随机化种子。
  int _stableHash(String value) {
    var hash = 0x811c9dc5;
    for (final unit in value.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0x7fffffff;
    }
    return hash;
  }
}

class _ScoredEntry {
  const _ScoredEntry({
    required this.entry,
    required this.score,
    required this.daysSincePlay,
    required this.hourMatch,
  });

  final ListeningHistoryEntry entry;
  final double score;
  final double daysSincePlay;
  final double hourMatch;
}
