import 'package:dio/dio.dart';

import '../../../../core/network/http_headers.dart';
import '../search_models.dart';
import 'platform_http.dart';
import 'platform_search_client.dart';

/// 网易云：使用 web 端 legacy 接口，无需登录即可搜索与获取热搜。
class NeteaseSearchClient implements PlatformSearchClient {
  NeteaseSearchClient(this._dio);

  final Dio _dio;

  static const _baseUrl = 'https://music.163.com';
  static final _headers = <String, String>{
    'Referer': 'https://music.163.com/',
    'User-Agent': desktopUserAgent,
  };

  @override
  Future<SearchResultPage> search(
    String keyword, {
    required int page,
    required int pageSize,
    CancelToken? cancelToken,
  }) async {
    final offset = (page - 1) * pageSize;
    final response = await _dio.post<String>(
      '$_baseUrl/api/cloudsearch/pc',
      data: {
        's': keyword,
        'type': 1,
        'limit': pageSize,
        'offset': offset,
        'total': true,
      },
      options: Options(
        contentType: Headers.formUrlEncodedContentType,
        headers: _headers,
        responseType: ResponseType.plain,
        receiveTimeout: const Duration(seconds: 8),
      ),
      cancelToken: cancelToken,
    );

    final body = decodeJsonResponse(response);
    final code = (body['code'] as num?)?.toInt();
    if (code != null && code != 200) {
      throw SearchException('网易云搜索失败（$code）');
    }

    final result = body['result'] as Map<String, dynamic>? ?? const {};
    final songs = (result['songs'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(_mapSong)
        .toList();
    final total = (result['songCount'] as num?)?.toInt() ?? 0;

    return SearchResultPage(
      songs: songs,
      hasMore: total > 0
          ? offset + songs.length < total
          : songs.length == pageSize,
    );
  }

  @override
  Future<List<HotKeyword>> hotSearches() async {
    final response = await _dio.post<String>(
      '$_baseUrl/api/search/hot',
      data: {'type': 1111},
      options: Options(
        contentType: Headers.formUrlEncodedContentType,
        headers: _headers,
        responseType: ResponseType.plain,
        receiveTimeout: const Duration(seconds: 6),
      ),
    );

    final body = decodeJsonResponse(response);
    final result = body['result'] as Map<String, dynamic>? ?? const {};
    final hots = (result['hots'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>();

    return [
      for (final item in hots)
        if ((item['first'] as String? ?? '').trim().isNotEmpty)
          HotKeyword(keyword: (item['first'] as String).trim()),
    ];
  }

  @override
  Future<List<String>> suggestions(
    String keyword, {
    CancelToken? cancelToken,
  }) async {
    final response = await _dio.post<String>(
      '$_baseUrl/api/search/suggest/keyword',
      data: {'s': keyword},
      options: Options(
        contentType: Headers.formUrlEncodedContentType,
        headers: _headers,
        responseType: ResponseType.plain,
        receiveTimeout: const Duration(seconds: 5),
      ),
      cancelToken: cancelToken,
    );

    final body = decodeJsonResponse(response);
    final code = (body['code'] as num?)?.toInt();
    if (code != null && code != 200) {
      throw SearchException('网易云搜索建议失败（$code）');
    }

    final result = body['result'] as Map<String, dynamic>? ?? const {};
    final matches = (result['allMatch'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>();
    final suggestions = <String>[];
    final seen = <String>{};
    for (final item in matches) {
      final keyword = (item['keyword'] as String? ?? '').trim();
      if (keyword.isNotEmpty && seen.add(keyword)) {
        suggestions.add(keyword);
      }
      if (suggestions.length >= 10) {
        break;
      }
    }
    return suggestions;
  }

  SearchSong _mapSong(Map<String, dynamic> json) {
    final album = json['al'] as Map<String, dynamic>? ?? const {};
    final artist = (json['ar'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map((item) => item['name'] as String? ?? '')
        .where((name) => name.isNotEmpty)
        .join(' / ');

    return SearchSong(
      id: '${json['id']}',
      title: json['name'] as String? ?? '',
      artist: artist.isEmpty ? '未知歌手' : artist,
      album: album['name'] as String? ?? '',
      duration: Duration(milliseconds: (json['dt'] as num?)?.toInt() ?? 0),
      coverUrl: _coverUrl(album['picUrl'] as String?),
      extras: qualitySizesExtras(
        standard: _qualitySize(json['l']),
        high: _qualitySize(json['h']),
        lossless: _qualitySize(json['sq']),
      ),
    );
  }

  /// 网易云歌曲对象里的 `l` / `h` / `sq` 带有 `size`（字节）。
  int? _qualitySize(Object? raw) {
    if (raw is! Map) {
      return null;
    }
    return (raw['size'] as num?)?.toInt();
  }

  String? _coverUrl(String? url) {
    if (url == null || url.isEmpty) {
      return null;
    }
    final httpsUrl = url.replaceFirst('http://', 'https://');
    return httpsUrl.contains('?') ? httpsUrl : '$httpsUrl?param=200y200';
  }
}
