import 'package:dio/dio.dart';

import '../../../../core/network/http_headers.dart';
import '../search_models.dart';
import 'platform_http.dart';
import 'platform_search_client.dart';

/// QQ 音乐：使用 web 端 legacy 搜索接口，无需签名即可分页。
class QqSearchClient implements PlatformSearchClient {
  QqSearchClient(this._dio);

  final Dio _dio;

  static const _headers = {
    'Referer': 'https://y.qq.com/',
    'User-Agent': desktopUserAgent,
  };

  @override
  Future<SearchResultPage> search(
    String keyword, {
    required int page,
    required int pageSize,
    CancelToken? cancelToken,
  }) async {
    final response = await _dio.get<String>(
      'https://c.y.qq.com/soso/fcgi-bin/search_for_qq_cp',
      queryParameters: {
        'format': 'json',
        'p': page,
        'n': pageSize,
        'w': keyword,
        'cr': 1,
        'g_tk': 5381,
        't': 0,
        'flag_qc': 0,
        'aggr': 1,
        'lossless': 0,
        'catZhida': 1,
        'platform': 'yqq.json',
        'needNewCode': 0,
        'new_json': 1,
        'remoteplace': 'txt.yqq.song',
        'ct': 24,
        'qqmusic_ver': 1298,
        'loginUin': 0,
        'hostUin': 0,
        'inCharset': 'utf-8',
        'outCharset': 'utf-8',
        'notice': 0,
        'uin': 0,
      },
      options: Options(
        headers: _headers,
        responseType: ResponseType.plain,
        receiveTimeout: const Duration(seconds: 8),
      ),
      cancelToken: cancelToken,
    );

    final body = decodeJsonResponse(response);
    final code = (body['code'] as num?)?.toInt();
    if (code != null && code != 0) {
      throw SearchException('QQ 音乐搜索失败（$code）');
    }

    final data = body['data'] as Map<String, dynamic>?;
    final song = data?['song'] as Map<String, dynamic>? ?? const {};
    final songs = (song['list'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(_mapSong)
        .toList();
    final total = (song['totalnum'] as num?)?.toInt() ?? 0;

    return SearchResultPage(
      songs: songs,
      hasMore: total > 0 ? page * pageSize < total : songs.length == pageSize,
    );
  }

  @override
  Future<List<HotKeyword>> hotSearches() async {
    final response = await _dio.get<String>(
      'https://c.y.qq.com/splcloud/fcgi-bin/gethotkey.fcg',
      queryParameters: {
        'format': 'json',
        'inCharset': 'utf-8',
        'outCharset': 'utf-8',
        'notice': 0,
        'platform': 'yqq',
        'needNewCode': 1,
      },
      options: Options(
        headers: _headers,
        responseType: ResponseType.plain,
        receiveTimeout: const Duration(seconds: 6),
      ),
    );

    final body = decodeJsonResponse(response);
    final data = body['data'] as Map<String, dynamic>? ?? const {};
    final items = (data['hotkey'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .take(20);

    return [
      for (final item in items)
        if ((item['k'] as String? ?? '').trim().isNotEmpty)
          HotKeyword(keyword: (item['k'] as String).trim()),
    ];
  }

  @override
  Future<List<String>> suggestions(
    String keyword, {
    CancelToken? cancelToken,
  }) async {
    final response = await _dio.get<String>(
      'https://c.y.qq.com/splcloud/fcgi-bin/smartbox_new.fcg',
      queryParameters: {
        'is_xml': '0',
        'format': 'json',
        'key': keyword,
        'loginUin': '0',
        'hostUin': '0',
        'inCharset': 'utf8',
        'outCharset': 'utf-8',
        'notice': '0',
        'platform': 'yqq',
        'needNewCode': '0',
      },
      options: Options(
        headers: _headers,
        responseType: ResponseType.plain,
        receiveTimeout: const Duration(seconds: 5),
      ),
      cancelToken: cancelToken,
    );

    final body = decodeJsonResponse(response);
    final code = (body['code'] as num?)?.toInt();
    if (code != null && code != 0) {
      throw SearchException('QQ 音乐搜索建议失败（$code）');
    }

    final data = body['data'] as Map<String, dynamic>? ?? const {};
    final song = data['song'] as Map<String, dynamic>? ?? const {};
    final items = (song['itemlist'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>();
    final suggestions = <String>[];
    final seen = <String>{};
    for (final item in items) {
      final name = (item['name'] as String? ?? '').trim();
      if (name.isEmpty) {
        continue;
      }
      final singer = (item['singer'] as String? ?? '').trim();
      final text = singer.isEmpty ? name : '$name - $singer';
      if (seen.add(text)) {
        suggestions.add(text);
      }
      if (suggestions.length >= 10) {
        break;
      }
    }
    return suggestions;
  }

  SearchSong _mapSong(Map<String, dynamic> json) {
    final artist = (json['singer'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map((item) => item['name'] as String? ?? '')
        .where((name) => name.isNotEmpty)
        .join(' / ');
    final albumMid = json['albummid'] as String? ?? '';
    final file = json['file'] as Map<String, dynamic>?;
    final mediaMid = file?['media_mid'] as String? ?? '';
    final songType = json['songtype'];

    // legacy 搜索返回扁平的 size128 / size320 / sizeflac，
    // musics.fcg 与歌单接口则放在 file.size_128mp3 等字段里。
    int? fileSize(String nestedKey, String flatKey) {
      final nested = file?[nestedKey];
      if (nested is num && nested > 0) {
        return nested.toInt();
      }
      final flat = json[flatKey];
      return flat is num && flat > 0 ? flat.toInt() : null;
    }

    return SearchSong(
      id: json['songmid'] as String? ?? '${json['songid']}',
      title: json['songname'] as String? ?? '',
      artist: artist.isEmpty ? '未知歌手' : artist,
      album: json['albumname'] as String? ?? '',
      duration: Duration(seconds: (json['interval'] as num?)?.toInt() ?? 0),
      coverUrl: albumMid.isEmpty
          ? null
          : 'https://y.gtimg.cn/music/photo_new/'
                'T002R150x150M000$albumMid.jpg',
      extras: {
        ...qualitySizesExtras(
          standard: fileSize('size_128mp3', 'size128'),
          high: fileSize('size_320mp3', 'size320'),
          lossless: fileSize('size_flac', 'sizeflac'),
        ),
        if (mediaMid.isNotEmpty) 'mediaMid': mediaMid,
        if (json['songid'] != null) 'songId': '${json['songid']}',
        'songType': ?songType,
      },
    );
  }
}
