import '../../search/data/search_models.dart';
import '../../search/data/search_platform.dart';
import '../library_models.dart';

/// 同一平台下同一首歌的唯一标识。
String librarySongKey(LibrarySong song) =>
    '${song.platform.name}:${song.song.id}';

/// 收藏与歌单共用的歌曲 JSON 编码。
///
/// 扁平化 [SearchSong] 字段，并保留 [SearchSong.extras]：QQ / 酷狗的
/// 换直链字段依赖它，丢失后无法重新播放。
Map<String, dynamic> librarySongToJson(LibrarySong song) {
  final data = song.song;
  return {
    'platform': song.platform.name,
    'id': data.id,
    'title': data.title,
    'artist': data.artist,
    'album': data.album,
    'durationMs': data.duration.inMilliseconds,
    'coverUrl': data.coverUrl,
    'extras': data.extras,
  };
}

/// 解析单首歌，字段缺失或平台失效时返回 null。
LibrarySong? librarySongFromJson(Object? raw) {
  if (raw is! Map) {
    return null;
  }

  final id = raw['id'];
  if (id is! String || id.isEmpty) {
    return null;
  }

  SearchPlatform? platform;
  final platformName = raw['platform'];
  for (final value in SearchPlatform.values) {
    if (value.name == platformName) {
      platform = value;
      break;
    }
  }
  if (platform == null) {
    return null;
  }

  final extras = <String, dynamic>{};
  final rawExtras = raw['extras'];
  if (rawExtras is Map) {
    rawExtras.forEach((key, value) {
      if (key is String && value != null) {
        extras[key] = value;
      }
    });
  }

  return (
    platform: platform,
    song: SearchSong(
      id: id,
      title: raw['title'] as String? ?? '',
      artist: raw['artist'] as String? ?? '未知歌手',
      album: raw['album'] as String? ?? '',
      duration: Duration(
        milliseconds: (raw['durationMs'] as num?)?.toInt() ?? 0,
      ),
      coverUrl: raw['coverUrl'] as String?,
      extras: extras,
    ),
  );
}

Map<String, dynamic> libraryPlaylistToJson(LibraryPlaylist playlist) {
  return {
    'id': playlist.id,
    'title': playlist.title,
    'description': playlist.description,
    'createdAt': playlist.createdAt.toIso8601String(),
    'coverPath': playlist.coverPath,
    'source': playlist.source.name,
    'sourcePlatform': playlist.sourcePlatform?.name,
    'sourcePlaylistId': playlist.sourcePlaylistId,
    'songs': [for (final song in playlist.songs) librarySongToJson(song)],
  };
}

/// 解析单个歌单，id / 标题 / 创建时间无效时返回 null。
LibraryPlaylist? libraryPlaylistFromJson(Object? raw) {
  if (raw is! Map) {
    return null;
  }

  final id = raw['id'];
  final title = raw['title'];
  if (id is! String || id.isEmpty || title is! String || title.trim().isEmpty) {
    return null;
  }

  final createdAt = DateTime.tryParse(raw['createdAt'] as String? ?? '');
  if (createdAt == null) {
    return null;
  }

  final songs = <LibrarySong>[];
  final rawSongs = raw['songs'];
  if (rawSongs is List) {
    for (final item in rawSongs) {
      final song = librarySongFromJson(item);
      if (song != null) {
        songs.add(song);
      }
    }
  }

  final coverPath = raw['coverPath'];
  final sourcePlaylistId = raw['sourcePlaylistId'];
  final description = raw['description'];

  return LibraryPlaylist(
    id: id,
    title: title.trim(),
    description: description is String ? description.trim() : '',
    createdAt: createdAt,
    songs: songs,
    coverPath: coverPath is String && coverPath.isNotEmpty ? coverPath : null,
    source: _playlistSourceFromJson(raw['source']),
    sourcePlatform: _playlistPlatformFromJson(raw['sourcePlatform']),
    sourcePlaylistId: sourcePlaylistId is String && sourcePlaylistId.isNotEmpty
        ? sourcePlaylistId
        : null,
  );
}

/// 旧版数据没有来源字段，按本地歌单处理。
PlaylistSource _playlistSourceFromJson(Object? raw) {
  for (final source in PlaylistSource.values) {
    if (source.name == raw) {
      return source;
    }
  }
  return PlaylistSource.local;
}

SearchPlatform? _playlistPlatformFromJson(Object? raw) {
  for (final platform in SearchPlatform.values) {
    if (platform.name == raw) {
      return platform;
    }
  }
  return null;
}
