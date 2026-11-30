import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sqflite/sqflite.dart';

import '../../../../core/storage/melo_database.dart';
import 'listening_stats_models.dart';

/// 从本地收听记录聚合首页与统计页需要的真实数据。
///
/// 逐日数据来自 [play_events]（每次播放结束时写入），当日新增歌曲数来自
/// [listening_history.first_played_at]；两者都只读取数据库，不依赖 UI 状态。
class ListeningStatsRepository {
  ListeningStatsRepository(this._database);

  final Future<MeloDatabase> _database;

  Future<ListeningStatsSnapshot> load({DateTime? now}) async {
    final reference = now ?? DateTime.now();
    final db = (await _database).db;
    final todayStart = DateTime(reference.year, reference.month, reference.day);
    final tomorrowStart = todayStart.add(const Duration(days: 1));
    final weekStart = todayStart.subtract(
      Duration(days: reference.weekday - 1),
    );
    final weekEnd = weekStart.add(const Duration(days: 7));
    final yearStart = DateTime(reference.year);
    final nextYearStart = DateTime(reference.year + 1);

    final weekRows = await db.query(
      'play_events',
      columns: const ['platform', 'song_id', 'started_at', 'listened_ms'],
      where: 'started_at >= ? AND started_at < ?',
      whereArgs: [
        weekStart.millisecondsSinceEpoch,
        weekEnd.millisecondsSinceEpoch,
      ],
    );

    final hourlyMs = List<int>.filled(24, 0);
    final weekMs = List<int>.filled(7, 0);
    final todayBySong = <String, _SongListening>{};
    var todayMs = 0;
    var todayPlays = 0;

    for (final row in weekRows) {
      final startedAt = _timeFromRow(row['started_at']);
      if (startedAt == null) {
        continue;
      }
      final listenedMs = _intFromRow(row['listened_ms']);
      final dayIndex = _dayIndex(startedAt, weekStart);
      if (dayIndex < 0 || dayIndex >= 7) {
        continue;
      }
      weekMs[dayIndex] += listenedMs;

      if (startedAt.isBefore(todayStart) ||
          !startedAt.isBefore(tomorrowStart)) {
        continue;
      }

      todayMs += listenedMs;
      todayPlays++;
      hourlyMs[startedAt.hour] += listenedMs;

      final platform = row['platform'] as String? ?? '';
      final songId = row['song_id'] as String? ?? '';
      if (platform.isEmpty || songId.isEmpty) {
        continue;
      }
      final key = '$platform:$songId';
      final current = todayBySong[key];
      if (current == null) {
        todayBySong[key] = _SongListening(
          platform: platform,
          songId: songId,
          listenedMs: listenedMs,
          plays: 1,
        );
      } else {
        current.listenedMs += listenedMs;
        current.plays++;
      }
    }

    final topTrack = await _loadTopTrack(db, todayBySong.values);

    final newSongCount =
        Sqflite.firstIntValue(
          await db.rawQuery(
            'SELECT COUNT(*) FROM listening_history '
            'WHERE first_played_at IS NOT NULL '
            'AND first_played_at >= ? AND first_played_at < ?',
            [
              todayStart.millisecondsSinceEpoch,
              tomorrowStart.millisecondsSinceEpoch,
            ],
          ),
        ) ??
        0;

    return ListeningStatsSnapshot(
      generatedAt: reference,
      todayDuration: Duration(milliseconds: todayMs),
      todayPlays: todayPlays,
      todayNewSongs: newSongCount,
      todayTopTrack: topTrack,
      hourlyMinutes: [
        for (final ms in hourlyMs) ms ~/ Duration.millisecondsPerMinute,
      ],
      week: [
        for (var index = 0; index < weekMs.length; index++)
          WeeklyListeningDay(
            label: weekdayLabels[index],
            duration: Duration(milliseconds: weekMs[index]),
          ),
      ],
      monthlySongCounts: await _loadMonthlySongCounts(
        db,
        yearStart,
        nextYearStart,
      ),
    );
  }

  /// 当日听得最久的曲目；没有有效收听时长时返回 null。
  Future<ListeningTopTrack?> _loadTopTrack(
    Database db,
    Iterable<_SongListening> songs,
  ) async {
    _SongListening? top;
    for (final song in songs) {
      if (song.listenedMs <= 0) {
        continue;
      }
      if (top == null || song.listenedMs > top.listenedMs) {
        top = song;
      }
    }
    if (top == null) {
      return null;
    }

    final rows = await db.query(
      'listening_history',
      where: 'platform = ? AND song_id = ?',
      whereArgs: [top.platform, top.songId],
      limit: 1,
    );
    if (rows.isEmpty) {
      return null;
    }
    final entry = listeningHistoryFromRow(rows.first);
    if (entry == null) {
      return null;
    }

    return ListeningTopTrack(
      platform: entry.platform,
      song: entry.song,
      listened: Duration(milliseconds: top.listenedMs),
      playCount: top.plays,
    );
  }

  /// 本年各月听过的不同歌曲数。
  ///
  /// 月份在 Dart 侧按本地时区拆分；SQLite 的 `localtime` 在部分平台不可用。
  Future<List<int>> _loadMonthlySongCounts(
    Database db,
    DateTime yearStart,
    DateTime nextYearStart,
  ) async {
    final rows = await db.query(
      'play_events',
      columns: const ['platform', 'song_id', 'started_at'],
      where: 'started_at >= ? AND started_at < ?',
      whereArgs: [
        yearStart.millisecondsSinceEpoch,
        nextYearStart.millisecondsSinceEpoch,
      ],
    );

    final monthlySongs = List<Set<String>>.generate(12, (_) => <String>{});
    for (final row in rows) {
      final startedAt = _timeFromRow(row['started_at']);
      final platform = row['platform'] as String? ?? '';
      final songId = row['song_id'] as String? ?? '';
      if (startedAt == null || platform.isEmpty || songId.isEmpty) {
        continue;
      }
      monthlySongs[startedAt.month - 1].add('$platform:$songId');
    }
    return [for (final songs in monthlySongs) songs.length];
  }

  /// 用 UTC 日期计算星期偏移，避免夏令时导致 inDays 偏差。
  int _dayIndex(DateTime time, DateTime weekStart) {
    final day = DateTime.utc(time.year, time.month, time.day);
    final start = DateTime.utc(weekStart.year, weekStart.month, weekStart.day);
    return day.difference(start).inDays;
  }

  DateTime? _timeFromRow(Object? value) {
    final millis = _intOrNull(value);
    return millis == null ? null : DateTime.fromMillisecondsSinceEpoch(millis);
  }

  int _intFromRow(Object? value) => _intOrNull(value) ?? 0;

  int? _intOrNull(Object? value) {
    if (value is int) {
      return value;
    }
    if (value is num) {
      return value.toInt();
    }
    return null;
  }
}

class _SongListening {
  _SongListening({
    required this.platform,
    required this.songId,
    required this.listenedMs,
    required this.plays,
  });

  final String platform;
  final String songId;
  int listenedMs;
  int plays;
}

final listeningStatsRepositoryProvider = Provider<ListeningStatsRepository>(
  (ref) => ListeningStatsRepository(ref.watch(meloDatabaseProvider)),
);
