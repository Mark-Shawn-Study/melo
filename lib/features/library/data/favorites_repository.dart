import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sqflite/sqflite.dart';

import '../../../core/storage/melo_database.dart';
import '../library_models.dart';

/// 收藏的 SQLite 持久化：新增/删除都只改一行，不再重写整个列表。
class FavoritesRepository {
  FavoritesRepository(this._database);

  final Future<MeloDatabase> _database;

  Future<List<LibrarySong>> load() async {
    final db = (await _database).db;
    final rows = await db.query(
      'favorites',
      orderBy: 'added_at DESC, rowid DESC',
    );

    final songs = <LibrarySong>[];
    for (final row in rows) {
      final song = librarySongFromRow(row);
      if (song != null) {
        songs.add(song);
      }
    }
    return songs;
  }

  Future<void> add(LibrarySong song) async {
    final db = (await _database).db;
    await db.insert('favorites', {
      ...librarySongToColumns(song),
      'added_at': DateTime.now().microsecondsSinceEpoch,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> remove(LibrarySong song) async {
    final db = (await _database).db;
    await db.delete(
      'favorites',
      where: 'platform = ? AND song_id = ?',
      whereArgs: [song.platform.name, song.song.id],
    );
  }
}

final favoritesRepositoryProvider = Provider<FavoritesRepository>(
  (ref) => FavoritesRepository(ref.watch(meloDatabaseProvider)),
);
