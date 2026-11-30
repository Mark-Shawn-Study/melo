import 'dart:convert';

import '../../accounts/data/kugou_auth_client.dart';
import '../../accounts/data/platform_account.dart';
import '../../search/data/search_models.dart';
import '../../search/data/search_platform.dart';
import '../library_models.dart';
import 'online_playlist_client.dart';
import 'online_playlist_models.dart';
import 'playlist_link_parser.dart';

/// 酷狗在线歌单：携带账号 token / userid 与设备信息直连官方网关。
class KugouOnlinePlaylistClient extends OnlinePlaylistClient {
  KugouOnlinePlaylistClient(this._auth);

  final KugouAuthClient _auth;

  static const _gatewayBase = 'https://gateway.kugou.com';
  static const _mobileBase = 'https://mobiles.kugou.com';

  @override
  Future<OnlinePlaylistPage> fetchPlaylists(
    PlatformAccount account, {
    int offset = 0,
    int limit = 50,
  }) async {
    final userid = account.cookies['userid'] ?? account.uid;
    final token = account.cookies['token'] ?? '';
    if (userid.isEmpty || token.isEmpty) {
      throw const OnlinePlaylistException(
        '酷狗账号缺少登录凭证，请重新登录',
        sessionExpired: true,
      );
    }

    final pageSize = limit > 0 ? limit : 50;
    final page = offset ~/ pageSize + 1;
    final data = await _post(
      account,
      '/v7/get_all_list',
      {
        'userid': userid,
        'token': token,
        'total_ver': 979,
        'type': 2,
        'page': page,
        'pagesize': pageSize,
      },
      extraParams: {'plat': '1', 'userid': userid, 'token': token},
      headers: const {'x-router': 'cloudlist.service.kugou.com'},
    );

    final items = _extractList(data);
    final playlists = <OnlinePlaylist>[];
    final seen = <String>{};
    for (final item in items) {
      final playlist = mapKugouOnlinePlaylist(item, uid: userid);
      if (playlist != null && seen.add(playlist.id)) {
        playlists.add(playlist);
      }
    }

    final total = onlineInt(data['total']);
    final hasMore =
        items.isNotEmpty &&
        (total > 0 ? offset + items.length < total : items.length >= pageSize);
    return OnlinePlaylistPage(
      playlists: playlists,
      hasMore: hasMore,
      // 酷狗是页码式接口；只要还有下一页，游标就按整页前进，
      // 避免过滤掉无效项后 offset 不整除页大小导致重复请求同一页。
      nextOffset: hasMore ? offset + pageSize : offset + items.length,
    );
  }

  @override
  Future<OnlinePlaylist> resolvePlaylist(
    PlatformAccount account,
    String address,
  ) async {
    final target = parsePlaylistId(SearchPlatform.kugou, address);
    if (target == null) {
      throw const OnlinePlaylistException('无法识别酷狗歌单链接，请检查后重试');
    }
    if (target.startsWith('gcid_')) {
      final gid = await _decodeGcid(account, target);
      if (gid == null) {
        throw const OnlinePlaylistException('酷狗歌单标识解析失败，请更换链接重试');
      }
      return _resolveCollection(account, gid);
    }
    if (target.startsWith('collection_')) {
      return _resolveCollection(account, target);
    }
    return _resolveSpecial(account, target);
  }

  /// 概念版 / 收藏类歌单：按 global_collection_id 取详情。
  Future<OnlinePlaylist> _resolveCollection(
    PlatformAccount account,
    String gid,
  ) async {
    final userid = account.cookies['userid'] ?? account.uid;
    final token = account.cookies['token'] ?? '';
    final envelope = await _postEnvelope(
      account,
      '/v3/get_list_info',
      {
        'data': [
          {'global_collection_id': gid},
        ],
        'userid': onlineInt(userid),
        'token': token,
      },
      headers: const {'x-router': 'pubsongs.kugou.com'},
    );
    final info = _kugouPlaylistInfo(envelope['data']);
    if (info == null) {
      throw const OnlinePlaylistException('歌单不存在或无法访问');
    }

    return OnlinePlaylist(
      platform: SearchPlatform.kugou,
      id: gid,
      title:
          onlineString(info['specialname']) ??
          onlineString(info['name']) ??
          onlineString(info['title']) ??
          onlineString(info['listname']) ??
          '未命名歌单',
      description: _kugouDescription(info),
      songCount: onlineInt(
        info['songcount'] ??
            info['song_count'] ??
            info['song_num'] ??
            info['count'],
      ),
      creator:
          onlineString(info['nickname']) ??
          onlineString(info['list_create_username']) ??
          onlineString(info['username']) ??
          '酷狗歌单',
      coverUrl: _kugouCover(
        onlineString(info['imgurl']) ??
            onlineString(info['pic']) ??
            onlineString(info['cover']) ??
            onlineString(info['sizable_cover']),
      ),
      extras: {'gid': gid},
    );
  }

  /// 普通版数字歌单：用移动端信息接口补全标题与封面。
  Future<OnlinePlaylist> _resolveSpecial(
    PlatformAccount account,
    String specialId,
  ) async {
    final data = await _mobileData(account, '/api/v5/special/info_v2', {
      'specialid': specialId,
      'global_specialid': '0',
    });
    final info = _kugouPlaylistInfo(data);
    if (info == null) {
      throw const OnlinePlaylistException('歌单不存在或无法访问');
    }

    final gcid =
        onlineString(info['global_collection_id']) ??
        onlineString(info['global_specialid']);
    final gid = gcid != null && gcid.startsWith('collection_') ? gcid : null;
    return OnlinePlaylist(
      platform: SearchPlatform.kugou,
      id: gid ?? 'special_$specialId',
      title:
          onlineString(info['specialname']) ??
          onlineString(info['name']) ??
          onlineString(info['title']) ??
          '未命名歌单',
      description: _kugouDescription(info),
      songCount: onlineInt(info['songcount'] ?? info['song_count']),
      creator:
          onlineString(info['nickname']) ??
          onlineString(info['username']) ??
          '酷狗歌单',
      coverUrl: _kugouCover(
        onlineString(info['imgurl']) ??
            onlineString(info['pic']) ??
            onlineString(info['cover']),
      ),
      extras: {'specialId': specialId, 'gid': ?gid},
    );
  }

  @override
  Future<OnlinePlaylistTrackPage> fetchTracks(
    PlatformAccount account,
    OnlinePlaylist playlist, {
    required int offset,
    required int limit,
  }) async {
    // 用户歌单优先使用新版接口；它明确支持自建与收藏歌单，并按页码分页。
    final listid = playlist.extras['listid'];
    if (listid != null && listid.isNotEmpty) {
      return _fetchUserTracks(
        account,
        playlist,
        listid: listid,
        offset: offset,
        limit: limit,
      );
    }

    final gid =
        playlist.extras['gid'] ??
        (playlist.id.startsWith('collection_') ? playlist.id : null);
    if (gid != null && gid.isNotEmpty) {
      return _fetchPublicTracks(
        account,
        playlist,
        gid: gid,
        offset: offset,
        limit: limit,
      );
    }

    final specialId = playlist.extras['specialId'];
    if (specialId != null && specialId.isNotEmpty) {
      return _fetchSpecialTracks(
        account,
        playlist,
        specialId: specialId,
        offset: offset,
        limit: limit,
      );
    }
    throw const OnlinePlaylistException('酷狗歌单缺少可用的标识');
  }

  /// 普通版数字歌单：移动端接口按页码分页。
  Future<OnlinePlaylistTrackPage> _fetchSpecialTracks(
    PlatformAccount account,
    OnlinePlaylist playlist, {
    required String specialId,
    required int offset,
    required int limit,
  }) async {
    final data = await _mobileData(account, '/api/v5/special/song_v2', {
      'specialid': specialId,
      'global_specialid': '0',
      'page': '${offset ~/ limit + 1}',
      'pagesize': '$limit',
    });
    final raw = data['info'];
    final rawItems = raw is List ? raw : const [];
    final songs = <LibrarySong>[];
    for (final item in rawItems) {
      if (item is Map) {
        final song = mapKugouOnlineSong(_stringKeyed(item));
        if (song != null) {
          songs.add(song);
        }
      }
    }

    final total = onlineInt(
      data['total'] ?? data['count'] ?? data['songcount'],
    );
    final nextOffset = offset + limit;
    final hasMore =
        rawItems.isNotEmpty &&
        (total > 0 ? nextOffset < total : rawItems.length >= limit);

    return OnlinePlaylistTrackPage(
      songs: songs,
      total: total,
      hasMore: hasMore,
      nextOffset: nextOffset,
      description: _kugouDescription(data),
    );
  }

  /// 公开 / 收藏歌单：`begin_idx` 精确定位，适合任意页大小。
  Future<OnlinePlaylistTrackPage> _fetchPublicTracks(
    PlatformAccount account,
    OnlinePlaylist playlist, {
    required String gid,
    required int offset,
    required int limit,
  }) async {
    final data = await _get(
      account,
      '/pubsongs/v2/get_other_list_file_nofilt',
      {
        'area_code': '1',
        'begin_idx': '$offset',
        'plat': '1',
        'type': '1',
        'mode': '1',
        'personal_switch': '1',
        'extend_fields': 'abtags,hot_cmt,popularization',
        'pagesize': '$limit',
        'global_collection_id': gid,
      },
    );
    return _pageFromData(data, offset: offset, limit: limit);
  }

  /// 用户自建 / 收藏歌单的新版接口：按页码分页。
  Future<OnlinePlaylistTrackPage> _fetchUserTracks(
    PlatformAccount account,
    OnlinePlaylist playlist, {
    required String listid,
    required int offset,
    required int limit,
  }) async {
    final userid = account.cookies['userid'] ?? account.uid;
    final token = account.cookies['token'] ?? '';
    final page = offset ~/ limit + 1;
    final data = await _post(
      account,
      '/v4/get_list_all_file',
      {
        'listid': listid,
        'userid': userid,
        'area_code': 1,
        'show_relate_goods': 0,
        'pagesize': limit,
        'allplatform': 1,
        'show_cover': 1,
        'type': 0,
        'token': token,
        'page': page,
      },
      headers: const {'x-router': 'cloudlist.service.kugou.com'},
    );
    return _pageFromData(data, offset: offset, limit: limit, pageBased: true);
  }

  OnlinePlaylistTrackPage _pageFromData(
    Map<String, dynamic> data, {
    required int offset,
    required int limit,
    bool pageBased = false,
  }) {
    final items = _extractList(data);
    final songs = <LibrarySong>[];
    for (final item in items) {
      final song = mapKugouOnlineSong(item);
      if (song != null) {
        songs.add(song);
      }
    }

    // 用户歌单接口用 count 表示总数；公开歌单接口用 total。
    final total = onlineInt(data['total'] ?? data['count']);
    // 页码型接口必须按页边界推进，避免过滤掉部分歌曲后重复请求同一页。
    final nextOffset = pageBased ? offset + limit : offset + items.length;
    final hasMore =
        items.isNotEmpty &&
        (total > 0 ? nextOffset < total : items.length >= limit);

    var description = _kugouDescription(data);
    if (description.isEmpty) {
      final listInfo = data['list_info'];
      if (listInfo is Map) {
        description = _kugouDescription(listInfo);
      }
    }

    return OnlinePlaylistTrackPage(
      songs: songs,
      total: total,
      hasMore: hasMore,
      nextOffset: nextOffset,
      description: description,
    );
  }

  Future<Map<String, dynamic>> _post(
    PlatformAccount account,
    String path,
    Map<String, Object?> body, {
    Map<String, String> extraParams = const {},
    Map<String, String> headers = const {},
  }) async {
    final envelope = await _postEnvelope(
      account,
      path,
      body,
      extraParams: extraParams,
      headers: headers,
    );
    return _unwrap(envelope);
  }

  /// 部分歌单详情接口把数据放在 `data` 数组里，先只校验状态再自行取字段。
  Future<Map<String, dynamic>> _postEnvelope(
    PlatformAccount account,
    String path,
    Map<String, Object?> body, {
    Map<String, String> extraParams = const {},
    Map<String, String> headers = const {},
  }) async {
    final response = await _auth.request(
      baseUrl: _gatewayBase,
      path: path,
      method: 'POST',
      extraParams: extraParams,
      cookies: account.cookies,
      data: jsonEncode(body),
      encryptType: 'android',
      headers: headers,
      device: _auth.deviceForAccount(account),
    );
    return _checkStatus(response.body);
  }

  Future<Map<String, dynamic>> _get(
    PlatformAccount account,
    String path,
    Map<String, String> params,
  ) async {
    final response = await _auth.request(
      baseUrl: _gatewayBase,
      path: path,
      method: 'GET',
      extraParams: params,
      cookies: account.cookies,
      encryptType: 'android',
      device: _auth.deviceForAccount(account),
    );
    return _unwrap(response.body);
  }

  /// 移动端（普通版 / 概念版）接口：使用 Web 签名请求 mobiles.kugou.com。
  Future<Map<String, dynamic>> _mobileData(
    PlatformAccount account,
    String path,
    Map<String, String> params,
  ) async {
    final response = await _auth.request(
      baseUrl: _mobileBase,
      path: path,
      method: 'GET',
      extraParams: {
        'appid': '1058',
        'srcappid': '2919',
        'clientver': '20000',
        'plat': '0',
        'version': '8000',
        ...params,
      },
      cookies: account.cookies,
      encryptType: 'web',
      headers: const {'Referer': 'https://m.kugou.com/'},
      device: _auth.deviceForAccount(account),
    );
    final body = _checkStatus(response.body);
    return _kugouBodyData(body);
  }

  /// 把 `gcid_...` 分享标识解码为 global_collection_id。
  Future<String?> _decodeGcid(PlatformAccount account, String gcid) async {
    final payload = jsonEncode({
      'ret_info': 1,
      'data': [
        {'id': gcid, 'id_type': 2},
      ],
    });
    try {
      final response = await _auth.request(
        baseUrl: 'https://t.kugou.com',
        path: '/v1/songlist/batch_decode',
        method: 'POST',
        extraParams: const {
          'appid': '1005',
          'clientver': '20109',
          'clienttime': '640612895',
          'dfid': '-',
          'mid': '0',
          'uuid': '-',
        },
        data: payload,
        headers: const {'Referer': 'https://m.kugou.com/'},
        device: _auth.deviceForAccount(account),
      );
      final data = _kugouBodyData(_checkStatus(response.body));
      final list = data['list'];
      if (list is List && list.isNotEmpty && list.first is Map) {
        return onlineString((list.first as Map)['global_collection_id']);
      }
    } catch (_) {
      return null;
    }
    return null;
  }

  Map<String, dynamic> _checkStatus(Map<String, dynamic> body) {
    final status = onlineInt(body['status']);
    final code = onlineInt(body['error_code'] ?? body['errcode']);
    if ((status == 0 || status == 1) && code == 0) {
      return body;
    }
    final message =
        onlineString(body['error_msg']) ??
        onlineString(body['error']) ??
        onlineString(body['errmsg']) ??
        '酷狗接口请求失败';
    throw OnlinePlaylistException(
      code > 0 ? '$message（$code）' : message,
      sessionExpired:
          code == 20010 ||
          code == 20017 ||
          message.contains('登录') ||
          message.contains('token'),
    );
  }

  Map<String, dynamic> _unwrap(Map<String, dynamic> body) {
    final data = _checkStatus(body)['data'];
    if (data is! Map) {
      throw const OnlinePlaylistException('酷狗接口返回数据异常');
    }
    return _stringKeyed(data);
  }

  static Map<String, dynamic> _kugouBodyData(Map<String, dynamic> body) {
    final data = body['data'];
    return data is Map ? _stringKeyed(data) : const {};
  }

  /// 详情接口可能把歌单放在 `data`、`data.info` 或 `data.list` 中。
  static Map<String, dynamic>? _kugouPlaylistInfo(Object? raw) {
    if (raw is List) {
      for (final item in raw) {
        final found = _kugouPlaylistInfo(item);
        if (found != null) {
          return found;
        }
      }
      return null;
    }
    if (raw is! Map) {
      return null;
    }
    final map = _stringKeyed(raw);
    if (map.containsKey('global_collection_id') ||
        map.containsKey('specialname') ||
        map.containsKey('songcount')) {
      return map;
    }
    for (final key in const ['info', 'list_info', 'list', 'data']) {
      if (map.containsKey(key)) {
        final found = _kugouPlaylistInfo(map[key]);
        if (found != null) {
          return found;
        }
      }
    }
    if (map.containsKey('name') || map.containsKey('title')) {
      return map;
    }
    return null;
  }

  static Map<String, dynamic> _stringKeyed(Map raw) {
    return raw.map((key, value) => MapEntry('$key', value));
  }

  static List<Map<String, dynamic>> _extractList(Map<String, dynamic> data) {
    final raw = data['info'] ?? data['list'] ?? data['songs'] ?? data['data'];
    return (raw as List? ?? const [])
        .whereType<Map<String, dynamic>>()
        .toList();
  }
}

OnlinePlaylist? mapKugouOnlinePlaylist(
  Map<String, dynamic> json, {
  required String uid,
}) {
  final listid =
      onlineString(json['listid']) ?? onlineString(json['list_create_listid']);
  final gid =
      onlineString(json['global_collection_id']) ??
      onlineString(json['global_collection_id_new']) ??
      onlineString(json['list_create_gid']);
  final id = gid ?? (listid == null ? null : 'list_$listid');
  if (id == null) {
    return null;
  }

  final owner =
      onlineString(json['list_create_userid']) ?? onlineString(json['userid']);
  final nickname =
      onlineString(json['list_create_username']) ??
      onlineString(json['username']) ??
      onlineString(json['nickname']);
  final cover =
      onlineString(json['pic']) ??
      onlineString(json['imgurl']) ??
      onlineString(json['img']) ??
      onlineString(json['cover']) ??
      onlineString(json['cover_url']) ??
      onlineString(json['sizable_cover']);

  return OnlinePlaylist(
    platform: SearchPlatform.kugou,
    id: id,
    title:
        onlineString(json['name']) ??
        onlineString(json['specialname']) ??
        onlineString(json['title']) ??
        onlineString(json['listname']) ??
        '未命名歌单',
    description: _kugouDescription(json),
    songCount: onlineInt(
      json['song_count'] ??
          json['songcount'] ??
          json['song_num'] ??
          json['count'],
    ),
    creator: owner == uid ? '我创建' : (nickname ?? '已收藏'),
    coverUrl: _kugouCover(cover),
    extras: {'listid': ?listid, 'gid': ?gid},
  );
}

LibrarySong? mapKugouOnlineSong(Map<String, dynamic> json) {
  final base = json['base'] is Map
      ? json['base'] as Map<dynamic, dynamic>
      : const <dynamic, dynamic>{};
  final audioInfo = json['audio_info'] is Map
      ? json['audio_info'] as Map<dynamic, dynamic>
      : const <dynamic, dynamic>{};
  final transParam = json['trans_param'];
  String? transValue(String key) {
    return transParam is Map ? onlineString(transParam[key]) : null;
  }

  final hash =
      (onlineString(json['hash']) ??
              onlineString(json['FileHash']) ??
              onlineString(audioInfo['hash']) ??
              onlineString(json['SQFileHash']) ??
              onlineString(json['HQFileHash']) ??
              onlineString(json['ResFileHash']) ??
              transValue('ogg_320_hash') ??
              transValue('ogg_128_hash') ??
              '')
          .toLowerCase();
  if (hash.isEmpty) {
    return null;
  }

  final rawName =
      onlineString(json['filename']) ??
      onlineString(json['FileName']) ??
      onlineString(json['name']) ??
      onlineString(json['songname']) ??
      onlineString(json['SongName']) ??
      onlineString(base['audio_name']) ??
      '';
  final parts = _splitKugouName(rawName);
  final singers = <String>[];
  for (final item in json['singerinfo'] as List? ?? const []) {
    if (item is Map) {
      final name = onlineString(item['name']);
      if (name != null) {
        singers.add(name);
      }
    }
  }
  final title =
      onlineString(json['songname']) ??
      onlineString(json['SongName']) ??
      onlineString(base['audio_name']) ??
      (parts.$2.isEmpty ? '未知歌曲' : parts.$2);
  final artist =
      onlineString(json['singername']) ??
      onlineString(json['SingerName']) ??
      (singers.isEmpty ? null : singers.join(' / ')) ??
      onlineString(base['author_name']) ??
      (parts.$1.isEmpty ? '未知歌手' : parts.$1);

  final albumInfo = json['album_info'];
  final albuminfo = json['albuminfo'];
  final albumAudioId =
      json['mixsongid'] ??
      json['MixSongID'] ??
      json['audio_id'] ??
      json['album_audio_id'] ??
      json['ID'] ??
      json['Audioid'] ??
      base['album_audio_id'];
  final albumId =
      json['album_id'] ??
      json['AlbumID'] ??
      base['album_id'] ??
      (albuminfo is Map ? albuminfo['id'] : null);
  final cover =
      onlineString(json['sizable_cover']) ??
      onlineString(json['album_sizable_cover']) ??
      onlineString(json['cover']) ??
      transValue('union_cover');
  final sizeSources = <Map<dynamic, dynamic>>[
    json,
    audioInfo,
    if (transParam is Map) transParam,
  ];

  return (
    platform: SearchPlatform.kugou,
    song: SearchSong(
      id: hash,
      title: title,
      artist: artist,
      album:
          onlineString(json['album_name']) ??
          onlineString(json['AlbumName']) ??
          onlineString(base['album_name']) ??
          (albumInfo is Map ? onlineString(albumInfo['album_name']) : null) ??
          (albuminfo is Map ? onlineString(albuminfo['name']) : null) ??
          '',
      duration: _kugouDuration(json, audioInfo),
      coverUrl: _kugouCover(cover),
      extras: {
        ...qualitySizesExtras(
          standard: _kugouQualitySize(sizeSources, const [
            'FileSize',
            'fileSize',
            'filesize',
            'file_size',
            'filesize_128',
            'ogg_128_filesize',
          ]),
          high: _firstPositive([
            _kugouQualitySize(sizeSources, const [
              'HQFileSize',
              'hqFileSize',
              'hqfilesize',
              'hq_file_size',
              'filesize_320',
              'ogg_320_filesize',
            ]),
            _kugouNestedSize(json['HQ']),
          ]),
          lossless: _firstPositive([
            _kugouQualitySize(sizeSources, const [
              'SQFileSize',
              'sqFileSize',
              'sqfilesize',
              'sq_file_size',
              'filesize_flac',
            ]),
            _kugouNestedSize(json['SQ']),
          ]),
        ),
        'albumAudioId': ?albumAudioId?.toString(),
        'albumId': ?albumId?.toString(),
      },
    ),
  );
}

/// 酷狗不同接口的大小字段命名不一致，按候选键依次查找。
int _kugouQualitySize(List<Map<dynamic, dynamic>> sources, List<String> keys) {
  for (final source in sources) {
    for (final key in keys) {
      final size = onlineInt(source[key]);
      if (size > 0) {
        return size;
      }
    }
  }
  return 0;
}

/// 返回第一个有效的大小；部分接口把高音质放在 `HQ` / `SQ` 子对象里。
int _firstPositive(List<int> values) {
  for (final value in values) {
    if (value > 0) {
      return value;
    }
  }
  return 0;
}

int _kugouNestedSize(Object? raw) {
  if (raw is! Map) {
    return 0;
  }
  return onlineInt(raw['FileSize']);
}

Duration _kugouDuration(
  Map<String, dynamic> json,
  Map<dynamic, dynamic> audioInfo,
) {
  final milliseconds = onlineInt(
    audioInfo['duration'] ?? audioInfo['timelength'] ?? json['timelen'],
  );
  if (milliseconds > 0) {
    return Duration(milliseconds: milliseconds);
  }
  return Duration(seconds: onlineInt(json['duration'] ?? json['Duration']));
}

(String, String) _splitKugouName(String raw) {
  final index = raw.indexOf(' - ');
  if (index <= 0) {
    return ('', raw.trim());
  }
  return (raw.substring(0, index).trim(), raw.substring(index + 3).trim());
}

String? _kugouCover(String? raw) {
  if (raw == null || raw.isEmpty) {
    return null;
  }
  return raw.replaceAll('{size}', '240').replaceFirst('http://', 'https://');
}

/// 酷狗的歌单描述字段在不同接口里命名不一致。
String _kugouDescription(Map<dynamic, dynamic> json) {
  for (final key in const [
    'intro',
    'description',
    'desc',
    'list_intro',
    'list_desc',
    'summary',
  ]) {
    final value = onlineString(json[key]);
    if (value != null && value.isNotEmpty) {
      return value;
    }
  }
  return '';
}
