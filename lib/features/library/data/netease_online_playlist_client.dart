import 'dart:convert';

import '../../accounts/data/account_http.dart';
import '../../accounts/data/netease_auth_client.dart';
import '../../accounts/data/platform_account.dart';
import '../../search/data/search_models.dart';
import '../../search/data/search_platform.dart';
import '../library_models.dart';
import 'online_playlist_client.dart';
import 'online_playlist_models.dart';
import 'playlist_link_parser.dart';

/// 网易云在线歌单：使用账号 Cookie 走 eapi，避免明文接口的 8821 风控。
class NeteaseOnlinePlaylistClient extends OnlinePlaylistClient {
  NeteaseOnlinePlaylistClient(this._auth);

  final NeteaseAuthClient _auth;

  /// 歌单详情里的 trackIds 在分页与「保存至本地」之间复用，避免重复请求。
  final Map<String, List<String>> _trackIdCache = {};

  /// 歌单详情里的描述；列表接口未返回时用它补全。
  final Map<String, String> _descriptionCache = {};

  @override
  Future<OnlinePlaylistPage> fetchPlaylists(
    PlatformAccount account, {
    int offset = 0,
    int limit = 50,
  }) async {
    final uid = onlineInt(account.uid);
    if (uid <= 0) {
      throw const OnlinePlaylistException(
        '网易云账号信息不完整，请重新登录',
        sessionExpired: true,
      );
    }

    final body = await _eapi(account, '/api/user/playlist', {
      'uid': uid,
      'limit': limit,
      'offset': offset,
      'includeVideo': true,
    });
    final items = (body['playlist'] as List? ?? const [])
        .whereType<Map<String, dynamic>>()
        .toList();

    final playlists = <OnlinePlaylist>[];
    final seen = <String>{};
    for (final item in items) {
      final playlist = mapNeteaseOnlinePlaylist(item, uid: '$uid');
      if (playlist != null && seen.add(playlist.id)) {
        playlists.add(playlist);
      }
    }

    return OnlinePlaylistPage(
      playlists: playlists,
      hasMore:
          items.isNotEmpty && (body['more'] == true || items.length >= limit),
      nextOffset: offset + items.length,
    );
  }

  @override
  Future<OnlinePlaylist> resolvePlaylist(
    PlatformAccount account,
    String address,
  ) async {
    final id = parsePlaylistId(SearchPlatform.netease, address);
    if (id == null) {
      throw const OnlinePlaylistException('无法识别网易云歌单链接，请检查后重试');
    }

    final body = await _eapi(account, '/api/v6/playlist/detail', {
      'id': id,
      'n': 100000,
      's': 8,
    });
    final detail = body['playlist'];
    if (detail is! Map<String, dynamic>) {
      throw const OnlinePlaylistException('歌单不存在或无法访问');
    }
    _cacheDetail(id, detail);

    final playlist = mapNeteaseOnlinePlaylist(
      detail,
      uid: '${onlineInt(account.uid)}',
    );
    if (playlist == null) {
      throw const OnlinePlaylistException('歌单不存在或无法访问');
    }
    return playlist;
  }

  @override
  Future<OnlinePlaylistTrackPage> fetchTracks(
    PlatformAccount account,
    OnlinePlaylist playlist, {
    required int offset,
    required int limit,
  }) async {
    final trackIds = await _trackIds(account, playlist);
    final total = trackIds.length;
    final slice = trackIds.skip(offset).take(limit).toList();
    final nextOffset = offset + slice.length;
    final description = _descriptionCache[playlist.id] ?? '';
    if (slice.isEmpty) {
      return OnlinePlaylistTrackPage(
        songs: const [],
        total: total,
        hasMore: false,
        nextOffset: nextOffset,
        description: description,
      );
    }

    final body = await _eapi(account, '/api/v3/song/detail', {
      'c': jsonEncode([
        for (final id in slice) {'id': int.tryParse(id) ?? id},
      ]),
    });
    final songs = <LibrarySong>[];
    for (final raw in body['songs'] as List? ?? const []) {
      if (raw is Map<String, dynamic>) {
        final song = mapNeteaseOnlineSong(raw);
        if (song != null) {
          songs.add((platform: SearchPlatform.netease, song: song));
        }
      }
    }

    return OnlinePlaylistTrackPage(
      songs: songs,
      total: total,
      hasMore: nextOffset < total,
      nextOffset: nextOffset,
      description: description,
    );
  }

  Future<List<String>> _trackIds(
    PlatformAccount account,
    OnlinePlaylist playlist,
  ) async {
    final cached = _trackIdCache[playlist.id];
    if (cached != null) {
      return cached;
    }

    final body = await _eapi(account, '/api/v6/playlist/detail', {
      'id': playlist.id,
      'n': 100000,
      's': 8,
    });
    final detail = body['playlist'];
    if (detail is! Map<String, dynamic>) {
      throw const OnlinePlaylistException('网易云歌单详情解析失败');
    }
    _cacheDetail(playlist.id, detail);
    return _trackIdCache[playlist.id] ?? const [];
  }

  /// 缓存歌单详情里的描述与 trackIds，避免详情页重复请求。
  void _cacheDetail(String playlistId, Map<String, dynamic> detail) {
    final description =
        onlineString(detail['description']) ?? onlineString(detail['desc']);
    if (description != null && description.isNotEmpty) {
      _descriptionCache[playlistId] = description;
    }

    final ids = <String>[];
    for (final item in detail['trackIds'] as List? ?? const []) {
      final id = item is Map ? onlineString(item['id']) : onlineString(item);
      if (id != null) {
        ids.add(id);
      }
    }
    if (ids.isEmpty) {
      for (final item in detail['tracks'] as List? ?? const []) {
        if (item is Map) {
          final id = onlineString(item['id']);
          if (id != null) {
            ids.add(id);
          }
        }
      }
    }
    if (ids.isNotEmpty) {
      _trackIdCache[playlistId] = ids;
    }
  }

  Future<Map<String, dynamic>> _eapi(
    PlatformAccount account,
    String path,
    Map<String, Object?> data,
  ) async {
    final response = await _auth.eapiPost(path, data, account.cookies);
    final body = decodeJsonMap(response);
    final code = onlineInt(body['code']);
    if (body['code'] != null && code != 200) {
      throw OnlinePlaylistException(
        code == 301 || code == 403 || code == 8821
            ? '网易云登录已失效，请重新登录'
            : '网易云接口请求失败（$code）',
        sessionExpired: code == 301 || code == 403 || code == 8821,
      );
    }
    return body;
  }
}

OnlinePlaylist? mapNeteaseOnlinePlaylist(
  Map<String, dynamic> json, {
  required String uid,
}) {
  final id = onlineString(json['id']);
  if (id == null) {
    return null;
  }
  final creator = json['creator'] is Map
      ? json['creator'] as Map<dynamic, dynamic>
      : const <dynamic, dynamic>{};
  final ownerId =
      onlineString(json['userId']) ?? onlineString(creator['userId']) ?? '';
  final nickname = onlineString(creator['nickname']);

  return OnlinePlaylist(
    platform: SearchPlatform.netease,
    id: id,
    title: onlineString(json['name']) ?? '未命名歌单',
    description:
        onlineString(json['description']) ?? onlineString(json['desc']) ?? '',
    songCount: onlineInt(json['trackCount']),
    creator: ownerId == uid ? '我创建' : (nickname ?? '已收藏'),
    coverUrl: _neteaseCover(onlineString(json['coverImgUrl'])),
  );
}

SearchSong? mapNeteaseOnlineSong(Map<String, dynamic> json) {
  final id = onlineString(json['id']);
  if (id == null) {
    return null;
  }
  final album = json['al'] is Map
      ? json['al'] as Map<dynamic, dynamic>
      : const <dynamic, dynamic>{};
  final artists = <String>[];
  for (final item in json['ar'] as List? ?? const []) {
    if (item is Map) {
      final name = onlineString(item['name']);
      if (name != null) {
        artists.add(name);
      }
    }
  }

  return SearchSong(
    id: id,
    title: onlineString(json['name']) ?? '未知歌曲',
    artist: artists.isEmpty ? '未知歌手' : artists.join(' / '),
    album: onlineString(album['name']) ?? '',
    duration: Duration(milliseconds: onlineInt(json['dt'])),
    coverUrl: _neteaseCover(onlineString(album['picUrl'])),
    extras: qualitySizesExtras(
      standard: _neteaseQualitySize(json['l']),
      high: _neteaseQualitySize(json['h']),
      lossless: _neteaseQualitySize(json['sq']),
    ),
  );
}

/// 网易云歌曲对象里的 `l` / `h` / `sq` 带有 `size`（字节）。
int? _neteaseQualitySize(Object? raw) {
  if (raw is! Map) {
    return null;
  }
  return (raw['size'] as num?)?.toInt();
}

String? _neteaseCover(String? raw) {
  if (raw == null || raw.isEmpty) {
    return null;
  }
  final httpsUrl = raw.replaceFirst('http://', 'https://');
  return httpsUrl.contains('?') ? httpsUrl : '$httpsUrl?param=300y300';
}
