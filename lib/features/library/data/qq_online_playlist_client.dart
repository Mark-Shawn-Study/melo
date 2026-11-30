import '../../accounts/data/platform_account.dart';
import '../../accounts/data/platform_auth_client.dart';
import '../../accounts/data/qq_auth_client.dart';
import '../../search/data/search_models.dart';
import '../../search/data/search_platform.dart';
import '../../../core/logging/app_logger.dart';
import '../library_models.dart';
import 'online_playlist_client.dart';
import 'online_playlist_models.dart';
import 'playlist_link_parser.dart';

/// QQ 音乐在线歌单。
///
/// 平台接口按工作区的 QQMusicApi（musicu 模块）实现：
/// `PlaylistBaseRead.GetPlaylistByUin` 取自建歌单，
/// `PlaylistFavRead.CgiGetPlaylistFavInfo` 取收藏歌单，
/// `DissInfo.CgiGetDiss` 分页读取歌单歌曲。
class QqOnlinePlaylistClient extends OnlinePlaylistClient {
  QqOnlinePlaylistClient(this._auth);

  final QqAuthClient _auth;

  @override
  Future<OnlinePlaylistPage> fetchPlaylists(
    PlatformAccount account, {
    int offset = 0,
    int limit = 50,
  }) async {
    final result = <OnlinePlaylist>[];
    final seen = <String>{};

    // 自建歌单与「我喜欢」只在第一页返回，数量通常很小。
    if (offset == 0) {
      final created = await _call(
        account,
        'music.musicasset.PlaylistBaseRead',
        'GetPlaylistByUin',
        {'uin': _musicId(account)},
      );
      final createdList =
          (created['v_playlist'] as List? ??
                  created['playlist'] as List? ??
                  const [])
              .whereType<Map<String, dynamic>>();

      for (final item in createdList) {
        final playlist = mapQqOnlinePlaylist(item, created: true);
        if (playlist != null && seen.add(_playlistKey(playlist))) {
          result.add(playlist);
        }
      }

      // 部分账号的「我喜欢」不在 GetPlaylistByUin 的返回里，补一条固定目录。
      if (!result.any((item) => item.extras['dirid'] == '201')) {
        final liked = await _fetchLikedPlaylist(account);
        if (liked != null && seen.add(_playlistKey(liked))) {
          result.insert(0, liked);
        }
      }
    }

    final euin = account.credential['encrypt_uin'] ?? '';
    if (euin.isEmpty) {
      return OnlinePlaylistPage(
        playlists: result,
        hasMore: false,
        nextOffset: offset + result.length,
      );
    }

    try {
      final pageSize = limit > 0 ? limit : 50;
      final data = await _call(
        account,
        'music.musicasset.PlaylistFavRead',
        'CgiGetPlaylistFavInfo',
        {'uin': euin, 'offset': offset, 'size': pageSize},
      );
      final items = (data['v_list'] as List? ?? const [])
          .whereType<Map<String, dynamic>>()
          .toList();
      for (final item in items) {
        final playlist = mapQqOnlinePlaylist(item, created: false);
        if (playlist != null && seen.add(_playlistKey(playlist))) {
          result.add(playlist);
        }
      }

      return OnlinePlaylistPage(
        playlists: result,
        hasMore: onlineInt(data['hasmore']) == 1 && items.isNotEmpty,
        nextOffset: offset + items.length,
      );
    } catch (error, stackTrace) {
      // 收藏歌单依赖 encrypt_uin；拉取失败不应影响自建歌单展示。
      appLogger.e('QQ 收藏歌单获取失败', error: error, stackTrace: stackTrace);
      return OnlinePlaylistPage(
        playlists: result,
        hasMore: false,
        nextOffset: offset + result.length,
      );
    }
  }

  Future<OnlinePlaylist?> _fetchLikedPlaylist(PlatformAccount account) async {
    try {
      final data = await _call(
        account,
        'music.srfDissInfo.DissInfo',
        'CgiGetDiss',
        {
          'disstid': 0,
          'dirid': 201,
          'tag': 0,
          'song_begin': 0,
          'song_num': 1,
          'userinfo': 0,
          'orderlist': 1,
          'onlysonglist': 0,
        },
      );
      final info = data['dirinfo'] is Map
          ? data['dirinfo'] as Map<dynamic, dynamic>
          : const <dynamic, dynamic>{};
      return OnlinePlaylist(
        platform: SearchPlatform.qqMusic,
        id: '0',
        title: onlineString(info['title']) ?? '我喜欢的音乐',
        description: _qqDescription(info),
        songCount: onlineInt(data['total_song_num']),
        creator: '我创建',
        coverUrl: _qqCover(onlineString(info['picurl'])),
        extras: const {'dirid': '201'},
      );
    } catch (error, stackTrace) {
      appLogger.e('QQ 我喜欢歌单获取失败', error: error, stackTrace: stackTrace);
      return null;
    }
  }

  @override
  Future<OnlinePlaylist> resolvePlaylist(
    PlatformAccount account,
    String address,
  ) async {
    final id = parsePlaylistId(SearchPlatform.qqMusic, address);
    if (id == null) {
      throw const OnlinePlaylistException('无法识别 QQ 音乐歌单链接，请检查后重试');
    }

    final data = await _call(
      account,
      'music.srfDissInfo.DissInfo',
      'CgiGetDiss',
      {
        'disstid': onlineInt(id),
        'dirid': 0,
        'tag': 0,
        'song_begin': 0,
        'song_num': 0,
        'userinfo': 1,
        'orderlist': 1,
        'onlysonglist': 0,
      },
    );
    final info = data['dirinfo'];
    if (info is! Map) {
      throw const OnlinePlaylistException('歌单不存在或无法访问');
    }
    final creator = info['creator'] is Map
        ? info['creator'] as Map<dynamic, dynamic>
        : const <dynamic, dynamic>{};

    var songCount = onlineInt(data['total_song_num']);
    if (songCount <= 0) {
      songCount = onlineInt(info['songnum']);
    }

    return OnlinePlaylist(
      platform: SearchPlatform.qqMusic,
      id: id,
      title:
          onlineString(info['title']) ??
          onlineString(info['dissname']) ??
          onlineString(info['name']) ??
          '未命名歌单',
      description: _qqDescription(info),
      songCount: songCount,
      creator:
          onlineString(creator['nick']) ??
          onlineString(info['nickname']) ??
          'QQ 音乐歌单',
      coverUrl: _qqCover(
        onlineString(info['picurl']) ?? onlineString(info['cover']),
      ),
    );
  }

  @override
  Future<OnlinePlaylistTrackPage> fetchTracks(
    PlatformAccount account,
    OnlinePlaylist playlist, {
    required int offset,
    required int limit,
  }) async {
    final isLiked = playlist.extras['dirid'] == '201';
    final data = await _call(
      account,
      'music.srfDissInfo.DissInfo',
      'CgiGetDiss',
      {
        'disstid': isLiked ? 0 : onlineInt(playlist.id),
        'dirid': isLiked ? 201 : 0,
        'tag': 0,
        'song_begin': offset,
        'song_num': limit,
        'userinfo': 0,
        'orderlist': 1,
        'onlysonglist': 0,
      },
    );

    final rawSongs = (data['songlist'] as List? ?? const [])
        .whereType<Map<String, dynamic>>()
        .toList();
    final songs = <LibrarySong>[];
    for (final raw in rawSongs) {
      final song = mapQqOnlineSong(raw);
      if (song != null) {
        songs.add(song);
      }
    }

    final info = data['dirinfo'] is Map
        ? data['dirinfo'] as Map<dynamic, dynamic>
        : const <dynamic, dynamic>{};
    var total = onlineInt(data['total_song_num']);
    if (total <= 0) {
      total = onlineInt(info['songnum']);
    }
    final consumed = rawSongs.length >= limit ? limit : rawSongs.length;
    final nextOffset = offset + consumed;
    final hasMore =
        rawSongs.isNotEmpty &&
        (onlineInt(data['hasmore']) == 1 || (total > 0 && nextOffset < total));

    return OnlinePlaylistTrackPage(
      songs: songs,
      total: total,
      hasMore: hasMore,
      nextOffset: nextOffset,
      description: _qqDescription(info),
    );
  }

  Future<Map<String, dynamic>> _call(
    PlatformAccount account,
    String module,
    String method,
    Map<String, Object?> param,
  ) async {
    try {
      return await _auth.requestMusicu(account, module, method, param);
    } on PlatformAuthException catch (error) {
      throw OnlinePlaylistException(
        error.message,
        sessionExpired: error.sessionExpired,
      );
    }
  }

  static String _musicId(PlatformAccount account) {
    final raw =
        account.cookies['uin'] ??
        account.cookies['qqmusic_uin'] ??
        account.credential['str_musicid'] ??
        account.credential['musicid'] ??
        account.uid;
    return raw.replaceFirst(RegExp('^[oO]'), '');
  }

  static String _playlistKey(OnlinePlaylist playlist) =>
      '${playlist.id}:${playlist.extras['dirid'] ?? ''}';
}

OnlinePlaylist? mapQqOnlinePlaylist(
  Map<String, dynamic> json, {
  required bool created,
}) {
  final dirid = onlineString(json['dirId']) ?? onlineString(json['dirid']);
  final title =
      onlineString(json['dirName']) ??
      onlineString(json['dissname']) ??
      onlineString(json['title']) ??
      onlineString(json['name']) ??
      '未命名歌单';
  final liked = dirid == '201' || title.contains('我喜欢');
  final id = _qqPlaylistId(json);
  if (id == null && !liked) {
    return null;
  }

  final nickname = onlineString(json['nickname']) ?? onlineString(json['nick']);
  return OnlinePlaylist(
    platform: SearchPlatform.qqMusic,
    id: liked ? '0' : id!,
    title: title,
    description: _qqDescription(json),
    songCount: onlineInt(
      json['songnum'] ?? json['songNum'] ?? json['song_cnt'],
    ),
    creator: created ? '我创建' : (nickname ?? '已收藏'),
    coverUrl: _qqCover(
      onlineString(json['picurl']) ??
          onlineString(json['bigpicUrl']) ??
          onlineString(json['picUrl']) ??
          onlineString(json['logo']),
    ),
    extras: liked ? const {'dirid': '201'} : const {},
  );
}

LibrarySong? mapQqOnlineSong(Map<String, dynamic> json) {
  final mid = onlineString(json['mid']) ?? onlineString(json['songmid']);
  if (mid == null) {
    return null;
  }
  final album = json['album'] is Map
      ? json['album'] as Map<dynamic, dynamic>
      : const <dynamic, dynamic>{};
  final file = json['file'] is Map
      ? json['file'] as Map<dynamic, dynamic>
      : const <dynamic, dynamic>{};
  final artists = <String>[];
  for (final item in json['singer'] as List? ?? const []) {
    if (item is Map) {
      final name = onlineString(item['name']) ?? onlineString(item['title']);
      if (name != null) {
        artists.add(name);
      }
    }
  }

  final albumMid =
      onlineString(album['mid']) ??
      onlineString(album['pmid']) ??
      onlineString(json['albummid']);
  final mediaMid =
      onlineString(file['media_mid']) ?? onlineString(json['media_mid']);
  final rawSongType = json['type'] ?? json['songtype'] ?? json['songType'];
  final songType = rawSongType == null ? null : onlineInt(rawSongType);

  int? fileSize(String nestedKey, String flatKey) {
    final nested = file[nestedKey];
    if (nested is num && nested > 0) {
      return nested.toInt();
    }
    final flat = json[flatKey];
    return flat is num && flat > 0 ? flat.toInt() : null;
  }

  return (
    platform: SearchPlatform.qqMusic,
    song: SearchSong(
      id: mid,
      title:
          onlineString(json['name']) ??
          onlineString(json['title']) ??
          onlineString(json['songname']) ??
          '未知歌曲',
      artist: artists.isEmpty ? '未知歌手' : artists.join(' / '),
      album:
          onlineString(album['name']) ?? onlineString(json['albumname']) ?? '',
      duration: Duration(seconds: onlineInt(json['interval'])),
      coverUrl: albumMid == null
          ? null
          : 'https://y.gtimg.cn/music/photo_new/'
                'T002R300x300M000$albumMid.jpg',
      extras: {
        ...qualitySizesExtras(
          standard: fileSize('size_128mp3', 'size128'),
          high: fileSize('size_320mp3', 'size320'),
          lossless: fileSize('size_flac', 'sizeflac'),
        ),
        'mediaMid': ?mediaMid,
        'songType': ?songType,
        'songId': ?onlineString(json['id']),
      },
    ),
  );
}

String? _qqPlaylistId(Map<String, dynamic> json) {
  for (final key in const ['dissid', 'tid', 'id']) {
    final value = onlineString(json[key]);
    if (value != null && value != '0') {
      return value;
    }
  }
  return null;
}

String? _qqCover(String? raw) {
  if (raw == null || raw.isEmpty) {
    return null;
  }
  final httpsUrl = raw.replaceFirst('http://', 'https://');
  // QQ 的专辑图 CDN 支持通过文件名里的尺寸段调整分辨率；
  // 歌单卡片统一使用 300x300，避免直接下发大图。
  return httpsUrl.replaceAllMapped(
    RegExp(r'T002R\d+x\d+M000'),
    (_) => 'T002R300x300M000',
  );
}

/// QQ 的歌单描述字段在不同接口里命名不一致。
String _qqDescription(Map<dynamic, dynamic> json) {
  for (final key in const [
    'desc',
    'description',
    'dissdesc',
    'intro',
    'summary',
  ]) {
    final value = onlineString(json[key]);
    if (value != null && value.isNotEmpty) {
      return value;
    }
  }
  return '';
}
