import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sqflite/sqflite.dart';

import '../../../core/storage/melo_database.dart';
import '../library_models.dart';

/// 歌单的 SQLite 持久化。
///
/// 歌单元信息与歌曲成员分表；成员变化只重写该歌单的歌曲行，不再整库重写。
class PlaylistsRepository {
  PlaylistsRepository(this._database);

  final Future<MeloDatabase> _database;

  Future<List<LibraryPlaylist>> load() async {
    final db = (await _database).db;
    final playlistRows = await db.query(
      'playlists',
      orderBy: 'created_at DESC, rowid DESC',
    );
    final songRows = await db.query(
      'playlist_songs',
      orderBy: 'playlist_id ASC, position ASC',
    );

    final songsByPlaylist = <String, List<LibrarySong>>{};
    for (final row in songRows) {
      final playlistId = row['playlist_id'];
      final song = librarySongFromRow(row);
      if (playlistId is String && song != null) {
        songsByPlaylist.putIfAbsent(playlistId, () => []).add(song);
      }
    }

    final playlists = <LibraryPlaylist>[];
    for (final row in playlistRows) {
      final id = row['id'];
      if (id is! String) {
        continue;
      }
      final playlist = playlistFromRow(row, songsByPlaylist[id] ?? const []);
      if (playlist != null) {
        playlists.add(playlist);
      }
    }
    return playlists;
  }

  Future<void> create(LibraryPlaylist playlist) async {
    final db = (await _database).db;
    await db.transaction((txn) async {
      await txn.insert(
        'playlists',
        playlistToRow(playlist),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      await _replaceSongs(txn, playlist.id, playlist.songs);
    });
  }

  Future<void> updateTitle(String id, String title) async {
    final db = (await _database).db;
    await db.update(
      'playlists',
      {'title': title},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> updateMeta({
    required String id,
    required String title,
    required String description,
    String? coverPath,
  }) async {
    final db = (await _database).db;
    await db.update(
      'playlists',
      {'title': title, 'description': description, 'cover_path': coverPath},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> remove(String id) async {
    final db = (await _database).db;
    await db.transaction((txn) async {
      await txn.delete(
        'playlist_songs',
        where: 'playlist_id = ?',
        whereArgs: [id],
      );
      await txn.delete('playlists', where: 'id = ?', whereArgs: [id]);
    });
  }

  Future<void> replaceSongs(String playlistId, List<LibrarySong> songs) async {
    final db = (await _database).db;
    await db.transaction((txn) => _replaceSongs(txn, playlistId, songs));
  }

  /// 只删除单行。位置允许留空，读取与追加都按 position 排序/取最大值，不受影响。
  Future<void> removeSong(String playlistId, LibrarySong song) async {
    final db = (await _database).db;
    await db.delete(
      'playlist_songs',
      where: 'playlist_id = ? AND platform = ? AND song_id = ?',
      whereArgs: [playlistId, song.platform.name, song.song.id],
    );
  }

  /// 只追加新行，避免为几首歌的追加重写整个歌单。
  Future<void> appendSongs(String playlistId, List<LibrarySong> songs) async {
    if (songs.isEmpty) {
      return;
    }

    final db = (await _database).db;
    await db.transaction((txn) async {
      final result = await txn.rawQuery(
        'SELECT COALESCE(MAX(position), -1) AS max_position '
        'FROM playlist_songs WHERE playlist_id = ?',
        [playlistId],
      );
      final start = (result.first['max_position'] as num?)?.toInt() ?? -1;

      final batch = txn.batch();
      for (var index = 0; index < songs.length; index++) {
        batch.insert('playlist_songs', {
          'playlist_id': playlistId,
          'position': start + 1 + index,
          ...librarySongToColumns(songs[index]),
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
      await batch.commit(noResult: true);
    });
  }

  Future<void> _replaceSongs(
    DatabaseExecutor txn,
    String playlistId,
    List<LibrarySong> songs,
  ) async {
    await txn.delete(
      'playlist_songs',
      where: 'playlist_id = ?',
      whereArgs: [playlistId],
    );
    if (songs.isEmpty) {
      return;
    }

    final batch = txn.batch();
    for (var index = 0; index < songs.length; index++) {
      batch.insert('playlist_songs', {
        'playlist_id': playlistId,
        'position': index,
        ...librarySongToColumns(songs[index]),
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }
    await batch.commit(noResult: true);
  }
}

final playlistsRepositoryProvider = Provider<PlaylistsRepository>(
  (ref) => PlaylistsRepository(ref.watch(meloDatabaseProvider)),
);
