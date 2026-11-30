import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sqflite/sqflite.dart';

import '../../../core/storage/melo_database.dart';
import '../../search/data/search_platform.dart';
import 'listening_history_entry.dart';

/// 收听历史的 SQLite 持久化。
///
/// 每首歌一行聚合记录，逐次播放行为写入 play_events；两者都按时间保留，
/// 避免历史无限增长。
class ListeningHistoryRepository {
  ListeningHistoryRepository(this._database);

  final Future<MeloDatabase> _database;

  /// 保留最近五年、最多两万首去重歌曲，覆盖长期回忆的挖掘范围。
  static const int maxEntries = 20000;
  static const Duration maxAge = Duration(days: 365 * 5);

  /// 播放事件保留一年，用于后续做时段偏好与负反馈分析。
  static const Duration eventMaxAge = Duration(days: 365);

  Future<List<ListeningHistoryEntry>> load() async {
    final db = (await _database).db;
    final rows = await db.query(
      'listening_history',
      where: 'played_at >= ?',
      whereArgs: [DateTime.now().subtract(maxAge).millisecondsSinceEpoch],
      orderBy: 'played_at DESC, rowid DESC',
      limit: maxEntries,
    );

    final entries = <ListeningHistoryEntry>[];
    for (final row in rows) {
      final entry = listeningHistoryFromRow(row);
      if (entry != null) {
        entries.add(entry);
      }
    }
    return entries;
  }

  /// 新增一首歌，或覆盖更新它的聚合数据。
  Future<void> upsert(ListeningHistoryEntry entry) async {
    final db = (await _database).db;
    await db.insert(
      'listening_history',
      listeningHistoryToRow(entry),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// 一次播放结束后，在同一事务里更新歌曲聚合并追加播放事件。
  Future<void> recordListening({
    required ListeningHistoryEntry entry,
    required DateTime startedAt,
    required Duration listened,
    required bool completed,
    required bool skipped,
    required String source,
  }) async {
    final db = (await _database).db;
    await db.transaction((txn) async {
      await txn.insert(
        'listening_history',
        listeningHistoryToRow(entry),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      await txn.insert('play_events', {
        'platform': entry.platform.name,
        'song_id': entry.song.id,
        'started_at': startedAt.millisecondsSinceEpoch,
        'listened_ms': listened.inMilliseconds,
        'completed': completed ? 1 : 0,
        'skipped': skipped ? 1 : 0,
        'source': source,
      });
    });
  }

  Future<void> remove({
    required SearchPlatform platform,
    required String songId,
  }) async {
    final db = (await _database).db;
    await db.delete(
      'listening_history',
      where: 'platform = ? AND song_id = ?',
      whereArgs: [platform.name, songId],
    );
  }

  /// 清理过期数据，并把历史控制在 [maxEntries] 首以内。
  Future<void> prune() async {
    final db = (await _database).db;
    final now = DateTime.now();

    await db.delete(
      'listening_history',
      where: 'played_at < ?',
      whereArgs: [now.subtract(maxAge).millisecondsSinceEpoch],
    );

    final count =
        Sqflite.firstIntValue(
          await db.rawQuery('SELECT COUNT(*) FROM listening_history'),
        ) ??
        0;
    if (count > maxEntries) {
      await db.rawDelete(
        'DELETE FROM listening_history WHERE rowid IN ('
        'SELECT rowid FROM listening_history ORDER BY played_at ASC LIMIT ?)',
        [count - maxEntries],
      );
    }

    await db.delete(
      'play_events',
      where: 'started_at < ?',
      whereArgs: [now.subtract(eventMaxAge).millisecondsSinceEpoch],
    );
  }
}

final listeningHistoryRepositoryProvider = Provider<ListeningHistoryRepository>(
  (ref) => ListeningHistoryRepository(ref.watch(meloDatabaseProvider)),
);
