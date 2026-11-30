import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

import '../../features/history/data/listening_history_entry.dart';
import '../../features/library/data/library_codec.dart';
import '../../features/library/library_models.dart';
import '../../features/search/data/search_models.dart';
import '../../features/search/data/search_platform.dart';
import 'preferences_provider.dart';

/// Melo 的本地关系型数据库。
///
/// 只承载会随使用持续增长、需要增量写入的数据：收听历史、逐次播放事件与
/// 收藏。歌单与设置仍放在 SharedPreferences 中。
class MeloDatabase {
  MeloDatabase._(this.db);

  final Database db;

  static const fileName = 'melo.db';
  static const schemaVersion = 5;

  static const _legacyListeningImportedKey = 'melo_db_legacy_imported_v1';
  static const _legacyHistoryKey = 'listening_history_v1';
  static const _legacyFavoritesKey = 'favorites_v1';
  static const _legacyPlaylistsKey = 'playlists_v1';
  static const _legacyPlaylistsImportedKey =
      'melo_db_legacy_playlists_imported_v1';

  static Future<MeloDatabase> open({
    String? path,
    SharedPreferencesAsync? preferences,
  }) async {
    final dbPath = path ?? p.join(await getDatabasesPath(), fileName);
    final db = await openDatabase(
      dbPath,
      version: schemaVersion,
      onCreate: _createSchema,
      onUpgrade: _upgradeSchema,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
        // WAL 让统计读取与播放结算写入不再互相阻塞；
        // NORMAL 在 WAL 模式下仍然保证崩溃一致性。
        await db.execute('PRAGMA journal_mode = WAL');
        await db.execute('PRAGMA synchronous = NORMAL');
      },
    );

    final database = MeloDatabase._(db);
    if (preferences != null) {
      await database._importLegacy(preferences);
    }
    return database;
  }

  Future<void> close() => db.close();

  static Future<void> _createSchema(Database db, int version) async {
    await db.execute('''
      CREATE TABLE listening_history (
        platform TEXT NOT NULL,
        song_id TEXT NOT NULL,
        title TEXT NOT NULL,
        artist TEXT NOT NULL,
        album TEXT NOT NULL,
        duration_ms INTEGER NOT NULL,
        cover_url TEXT,
        extras_json TEXT NOT NULL,
        played_at INTEGER NOT NULL,
        first_played_at INTEGER,
        play_count INTEGER NOT NULL,
        total_listened_ms INTEGER NOT NULL,
        completed_plays INTEGER NOT NULL,
        skipped_plays INTEGER NOT NULL,
        PRIMARY KEY (platform, song_id)
      )
    ''');
    await db.execute(
      'CREATE INDEX idx_history_played_at '
      'ON listening_history(played_at DESC)',
    );
    await db.execute(
      'CREATE INDEX idx_history_first_played_at '
      'ON listening_history(first_played_at)',
    );

    await db.execute('''
      CREATE TABLE play_events (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        platform TEXT NOT NULL,
        song_id TEXT NOT NULL,
        started_at INTEGER NOT NULL,
        listened_ms INTEGER NOT NULL,
        completed INTEGER NOT NULL,
        skipped INTEGER NOT NULL,
        source TEXT NOT NULL
      )
    ''');
    await db.execute(
      'CREATE INDEX idx_play_events_started_at '
      'ON play_events(started_at DESC)',
    );

    await db.execute('''
      CREATE TABLE favorites (
        platform TEXT NOT NULL,
        song_id TEXT NOT NULL,
        title TEXT NOT NULL,
        artist TEXT NOT NULL,
        album TEXT NOT NULL,
        duration_ms INTEGER NOT NULL,
        cover_url TEXT,
        extras_json TEXT NOT NULL,
        added_at INTEGER NOT NULL,
        PRIMARY KEY (platform, song_id)
      )
    ''');
    await db.execute(
      'CREATE INDEX idx_favorites_added_at ON favorites(added_at DESC)',
    );

    await _createPlaylistSchema(db);
  }

  static Future<void> _createPlaylistSchema(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS playlists (
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        description TEXT NOT NULL DEFAULT '',
        created_at INTEGER NOT NULL,
        cover_path TEXT,
        source TEXT NOT NULL DEFAULT 'local',
        source_platform TEXT,
        source_playlist_id TEXT
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS playlist_songs (
        playlist_id TEXT NOT NULL,
        position INTEGER NOT NULL,
        platform TEXT NOT NULL,
        song_id TEXT NOT NULL,
        title TEXT NOT NULL,
        artist TEXT NOT NULL,
        album TEXT NOT NULL,
        duration_ms INTEGER NOT NULL,
        cover_url TEXT,
        extras_json TEXT NOT NULL,
        PRIMARY KEY (playlist_id, position),
        FOREIGN KEY (playlist_id) REFERENCES playlists(id) ON DELETE CASCADE
      )
    ''');
  }

  static Future<void> _upgradeSchema(
    Database db,
    int oldVersion,
    int newVersion,
  ) async {
    if (oldVersion < 2) {
      // 歌单表在 v2 才引入；这里直接按最新结构建表。
      await _createPlaylistSchema(db);
    } else {
      if (oldVersion < 3) {
        // v2 的旧歌单没有来源信息，统一视为本地创建。
        await db.execute(
          "ALTER TABLE playlists ADD COLUMN source TEXT NOT NULL DEFAULT 'local'",
        );
        await db.execute(
          'ALTER TABLE playlists ADD COLUMN source_platform TEXT',
        );
        await db.execute(
          'ALTER TABLE playlists ADD COLUMN source_playlist_id TEXT',
        );
      }
      if (oldVersion < 4) {
        // 旧歌单没有描述，回落为空字符串。
        await db.execute(
          "ALTER TABLE playlists ADD COLUMN description TEXT NOT NULL DEFAULT ''",
        );
      }
    }
    if (oldVersion < 5) {
      // 「今日新增」统计按首次播放时间过滤，补上索引避免全表扫描。
      // 老版本可能还没有历史表，先确认存在再建索引。
      final tables = await db.rawQuery(
        "SELECT 1 FROM sqlite_master "
        "WHERE type = 'table' AND name = 'listening_history' LIMIT 1",
      );
      if (tables.isNotEmpty) {
        await db.execute(
          'CREATE INDEX IF NOT EXISTS idx_history_first_played_at '
          'ON listening_history(first_played_at)',
        );
      }
    }
  }

  /// 把旧版 SharedPreferences 中的历史、收藏与歌单一次性导入 SQLite。
  ///
  /// 使用 [ConflictAlgorithm.ignore]，避免覆盖数据库中已经更新的记录；
  /// 迁移失败时不写完成标记，下次启动会重试。
  Future<void> _importLegacy(SharedPreferencesAsync preferences) async {
    await _importLegacyListening(preferences);
    await _importLegacyPlaylists(preferences);
  }

  Future<void> _importLegacyListening(
    SharedPreferencesAsync preferences,
  ) async {
    try {
      if (await preferences.getBool(_legacyListeningImportedKey) ?? false) {
        return;
      }

      final history = _decodeLegacyHistory(
        await preferences.getString(_legacyHistoryKey),
      );
      final favorites = _decodeLegacyFavorites(
        await preferences.getString(_legacyFavoritesKey),
      );

      if (history.isNotEmpty || favorites.isNotEmpty) {
        await db.transaction((txn) async {
          final batch = txn.batch();

          for (final entry in history) {
            batch.insert(
              'listening_history',
              listeningHistoryToRow(entry),
              conflictAlgorithm: ConflictAlgorithm.ignore,
            );
          }

          // 旧收藏只有顺序，没有时间戳；用递减的微秒值保留「新收藏在前」。
          final base = DateTime.now().microsecondsSinceEpoch;
          for (var index = 0; index < favorites.length; index++) {
            batch.insert('favorites', {
              ...librarySongToColumns(favorites[index]),
              'added_at': base - index,
            }, conflictAlgorithm: ConflictAlgorithm.ignore);
          }

          await batch.commit(noResult: true);
        });
      }

      await preferences.setBool(_legacyListeningImportedKey, true);
    } catch (_) {
      // 迁移失败不阻断启动。
    }
  }

  Future<void> _importLegacyPlaylists(
    SharedPreferencesAsync preferences,
  ) async {
    try {
      if (await preferences.getBool(_legacyPlaylistsImportedKey) ?? false) {
        return;
      }

      final playlists = _decodeLegacyPlaylists(
        await preferences.getString(_legacyPlaylistsKey),
      );
      if (playlists.isNotEmpty) {
        await db.transaction((txn) async {
          final batch = txn.batch();

          // 旧列表是新歌单在前；倒序插入，让 rowid 与创建顺序一致。
          for (final playlist in playlists.reversed) {
            batch.insert(
              'playlists',
              playlistToRow(playlist),
              conflictAlgorithm: ConflictAlgorithm.ignore,
            );
            for (var index = 0; index < playlist.songs.length; index++) {
              batch.insert('playlist_songs', {
                'playlist_id': playlist.id,
                'position': index,
                ...librarySongToColumns(playlist.songs[index]),
              }, conflictAlgorithm: ConflictAlgorithm.ignore);
            }
          }

          await batch.commit(noResult: true);
        });
      }

      await preferences.setBool(_legacyPlaylistsImportedKey, true);
    } catch (_) {
      // 迁移失败不阻断启动。
    }
  }
}

/// 全局数据库；首次读取时打开，并完成旧版数据迁移。
final meloDatabaseProvider = Provider<Future<MeloDatabase>>((ref) {
  final preferences = ref.watch(preferencesProvider);
  final future = MeloDatabase.open(preferences: preferences);
  ref.onDispose(() {
    unawaited(
      future.then((database) => database.close()).catchError((Object _) {}),
    );
  });
  return future;
});

Map<String, Object?> listeningHistoryToRow(ListeningHistoryEntry entry) {
  return {
    'platform': entry.platform.name,
    'song_id': entry.song.id,
    'title': entry.song.title,
    'artist': entry.song.artist,
    'album': entry.song.album,
    'duration_ms': entry.song.duration.inMilliseconds,
    'cover_url': entry.song.coverUrl,
    'extras_json': jsonEncode(entry.song.extras),
    'played_at': entry.playedAt.millisecondsSinceEpoch,
    'first_played_at': entry.firstPlayedAt?.millisecondsSinceEpoch,
    'play_count': entry.playCount,
    'total_listened_ms': entry.totalListenedMs,
    'completed_plays': entry.completedPlays,
    'skipped_plays': entry.skippedPlays,
  };
}

ListeningHistoryEntry? listeningHistoryFromRow(Map<String, Object?> row) {
  final platform = _platformFromName(row['platform']);
  final id = row['song_id'];
  final playedAt = _dateTimeFromMilliseconds(row['played_at']);
  if (platform == null || id is! String || id.isEmpty || playedAt == null) {
    return null;
  }

  return ListeningHistoryEntry(
    platform: platform,
    song: SearchSong(
      id: id,
      title: row['title'] as String? ?? '',
      artist: row['artist'] as String? ?? '未知歌手',
      album: row['album'] as String? ?? '',
      duration: Duration(
        milliseconds: (row['duration_ms'] as num?)?.toInt() ?? 0,
      ),
      coverUrl: row['cover_url'] as String?,
      extras: _extrasFromJson(row['extras_json']),
    ),
    playedAt: playedAt,
    firstPlayedAt: _dateTimeFromMilliseconds(row['first_played_at']),
    playCount: (row['play_count'] as num?)?.toInt() ?? 1,
    totalListenedMs: (row['total_listened_ms'] as num?)?.toInt() ?? 0,
    completedPlays: (row['completed_plays'] as num?)?.toInt() ?? 0,
    skippedPlays: (row['skipped_plays'] as num?)?.toInt() ?? 0,
  );
}

Map<String, Object?> librarySongToColumns(LibrarySong favorite) {
  final song = favorite.song;
  return {
    'platform': favorite.platform.name,
    'song_id': song.id,
    'title': song.title,
    'artist': song.artist,
    'album': song.album,
    'duration_ms': song.duration.inMilliseconds,
    'cover_url': song.coverUrl,
    'extras_json': jsonEncode(song.extras),
  };
}

LibrarySong? librarySongFromRow(Map<String, Object?> row) {
  final platform = _platformFromName(row['platform']);
  final id = row['song_id'];
  if (platform == null || id is! String || id.isEmpty) {
    return null;
  }

  return (
    platform: platform,
    song: SearchSong(
      id: id,
      title: row['title'] as String? ?? '',
      artist: row['artist'] as String? ?? '未知歌手',
      album: row['album'] as String? ?? '',
      duration: Duration(
        milliseconds: (row['duration_ms'] as num?)?.toInt() ?? 0,
      ),
      coverUrl: row['cover_url'] as String?,
      extras: _extrasFromJson(row['extras_json']),
    ),
  );
}

Map<String, Object?> playlistToRow(LibraryPlaylist playlist) {
  return {
    'id': playlist.id,
    'title': playlist.title,
    'description': playlist.description,
    'created_at': playlist.createdAt.millisecondsSinceEpoch,
    'cover_path': playlist.coverPath,
    'source': playlist.source.name,
    'source_platform': playlist.sourcePlatform?.name,
    'source_playlist_id': playlist.sourcePlaylistId,
  };
}

LibraryPlaylist? playlistFromRow(
  Map<String, Object?> row,
  List<LibrarySong> songs,
) {
  final id = row['id'];
  final title = row['title'];
  final createdAt = _dateTimeFromMilliseconds(row['created_at']);
  if (id is! String ||
      id.isEmpty ||
      title is! String ||
      title.isEmpty ||
      createdAt == null) {
    return null;
  }

  final coverPath = row['cover_path'];
  final sourcePlaylistId = row['source_playlist_id'];
  return LibraryPlaylist(
    id: id,
    title: title,
    description: row['description'] as String? ?? '',
    createdAt: createdAt,
    songs: songs,
    coverPath: coverPath is String && coverPath.isNotEmpty ? coverPath : null,
    source: _playlistSourceFromName(row['source']),
    sourcePlatform: _platformFromName(row['source_platform']),
    sourcePlaylistId: sourcePlaylistId is String && sourcePlaylistId.isNotEmpty
        ? sourcePlaylistId
        : null,
  );
}

List<ListeningHistoryEntry> _decodeLegacyHistory(String? raw) {
  if (raw == null || raw.isEmpty) {
    return const [];
  }
  try {
    final decoded = jsonDecode(raw);
    if (decoded is! List) {
      return const [];
    }
    return decoded
        .whereType<Map<String, dynamic>>()
        .map(ListeningHistoryEntry.fromJson)
        .whereType<ListeningHistoryEntry>()
        .toList();
  } catch (_) {
    return const [];
  }
}

List<LibrarySong> _decodeLegacyFavorites(String? raw) {
  if (raw == null || raw.isEmpty) {
    return const [];
  }
  try {
    final decoded = jsonDecode(raw);
    if (decoded is! List) {
      return const [];
    }
    return decoded.map(librarySongFromJson).whereType<LibrarySong>().toList();
  } catch (_) {
    return const [];
  }
}

List<LibraryPlaylist> _decodeLegacyPlaylists(String? raw) {
  if (raw == null || raw.isEmpty) {
    return const [];
  }
  try {
    final decoded = jsonDecode(raw);
    if (decoded is! List) {
      return const [];
    }
    return decoded
        .map(libraryPlaylistFromJson)
        .whereType<LibraryPlaylist>()
        .toList();
  } catch (_) {
    return const [];
  }
}

SearchPlatform? _platformFromName(Object? value) {
  if (value is! String) {
    return null;
  }
  for (final platform in SearchPlatform.values) {
    if (platform.name == value) {
      return platform;
    }
  }
  return null;
}

PlaylistSource _playlistSourceFromName(Object? value) {
  if (value is String) {
    for (final source in PlaylistSource.values) {
      if (source.name == value) {
        return source;
      }
    }
  }
  return PlaylistSource.local;
}

DateTime? _dateTimeFromMilliseconds(Object? value) {
  if (value is! int) {
    return null;
  }
  return DateTime.fromMillisecondsSinceEpoch(value);
}

Map<String, dynamic> _extrasFromJson(Object? raw) {
  if (raw is! String || raw.isEmpty) {
    return const {};
  }
  try {
    final decoded = jsonDecode(raw);
    if (decoded is Map) {
      return {
        for (final entry in decoded.entries)
          if (entry.key is String && entry.value != null)
            entry.key as String: entry.value,
      };
    }
  } catch (_) {
    // 忽略损坏的 extras，歌曲仍可展示，只是可能无法换取播放直链。
  }
  return const {};
}
