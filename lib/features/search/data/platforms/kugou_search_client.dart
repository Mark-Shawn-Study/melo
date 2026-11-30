import 'dart:convert';

import 'package:dio/dio.dart';

import '../search_models.dart';
import 'kugou_signature.dart';
import 'platform_http.dart';
import 'platform_search_client.dart';

/// 酷狗：请求需要 MD5 签名，签名算法与 KuGouMusicApi 的 Android 签名一致。
class KugouSearchClient implements PlatformSearchClient {
  KugouSearchClient(this._dio);

  final Dio _dio;

  @override
  Future<SearchResultPage> search(
    String keyword, {
    required int page,
    required int pageSize,
    CancelToken? cancelToken,
  }) async {
    final clientTime = KugouSignature.clientTime();
    final params = <String, String>{
      ...KugouSignature.defaultParams(clientTime),
      'albumhide': '0',
      'iscorrection': '1',
      'keyword': keyword,
      'nocollect': '0',
      'page': '$page',
      'pagesize': '$pageSize',
      'platform': 'AndroidFilter',
    };

    final response = await _get(
      url: 'https://gateway.kugou.com/v3/search/song',
      params: params,
      clientTime: clientTime,
      router: 'complexsearch.kugou.com',
      cancelToken: cancelToken,
      receiveTimeout: const Duration(seconds: 8),
    );

    final body = decodeJsonResponse(response);
    if ((body['status'] as num?)?.toInt() != 1) {
      throw SearchException(
        '酷狗搜索失败（${body['error_msg'] ?? body['errcode'] ?? body['status']}）',
      );
    }

    final data = body['data'] as Map<String, dynamic>? ?? const {};
    final songs = (data['lists'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(_mapSong)
        .toList();
    final total = (data['total'] as num?)?.toInt() ?? 0;

    return SearchResultPage(
      songs: songs,
      hasMore: total > 0 ? page * pageSize < total : songs.length == pageSize,
    );
  }

  @override
  Future<List<HotKeyword>> hotSearches() async {
    final clientTime = KugouSignature.clientTime();
    final params = <String, String>{
      ...KugouSignature.defaultParams(clientTime),
      'navid': '1',
      'plat': '2',
    };

    final response = await _get(
      url: 'https://gateway.kugou.com/api/v3/search/hot_tab',
      params: params,
      clientTime: clientTime,
      router: 'msearch.kugou.com',
    );

    final body = decodeJsonResponse(response);
    if ((body['status'] as num?)?.toInt() != 1) {
      throw const SearchException('酷狗热搜获取失败');
    }

    final data = body['data'] as Map<String, dynamic>? ?? const {};
    final tabs = (data['list'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>();

    final keywords = <String>[];
    final seen = <String>{};
    for (final tab in tabs) {
      final items = (tab['keywords'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>();
      for (final item in items) {
        final keyword = (item['keyword'] as String? ?? '').trim();
        if (keyword.isNotEmpty && seen.add(keyword)) {
          keywords.add(keyword);
        }
        if (keywords.length >= 20) {
          break;
        }
      }
      if (keywords.length >= 20) {
        break;
      }
    }

    return [for (final keyword in keywords) HotKeyword(keyword: keyword)];
  }

  @override
  Future<List<String>> suggestions(
    String keyword, {
    CancelToken? cancelToken,
  }) async {
    final response = await _dio.get<dynamic>(
      'https://searchtip.kugou.com/getSearchTip',
      queryParameters: {'MusicTipCount': 10, 'keyword': keyword},
      options: Options(
        headers: {'referer': 'https://www.kugou.com/'},
        receiveTimeout: const Duration(seconds: 5),
      ),
      cancelToken: cancelToken,
    );

    dynamic body = response.data;
    if (body is String) {
      try {
        body = jsonDecode(body);
      } on FormatException {
        return const [];
      }
    }

    // 响应可能是 { "data": [{ "RecordDatas": [...] }] }、[ {...} ]
    // 或 { "info": [...] }，统一取出第一组 RecordDatas。
    dynamic data = body;
    if (body is Map) {
      data = body['data'] ?? body['info'] ?? const [];
    }
    if (data is! List || data.isEmpty) {
      return const [];
    }

    final first = data.first;
    if (first is! Map) {
      return const [];
    }
    final records = first['RecordDatas'];
    if (records is! List) {
      return const [];
    }

    final suggestions = <String>[];
    final seen = <String>{};
    for (final record in records) {
      if (record is! Map) {
        continue;
      }
      final hint = (record['HintInfo'] as String? ?? '').trim();
      if (hint.isNotEmpty && seen.add(hint)) {
        suggestions.add(hint);
      }
      if (suggestions.length >= 10) {
        break;
      }
    }
    return suggestions;
  }

  Future<Response<String>> _get({
    required String url,
    required Map<String, String> params,
    required int clientTime,
    required String router,
    CancelToken? cancelToken,
    Duration receiveTimeout = const Duration(seconds: 6),
  }) {
    return _dio.get<String>(
      url,
      queryParameters: {...params, 'signature': KugouSignature.sign(params)},
      options: Options(
        headers: {...KugouSignature.headers(clientTime), 'x-router': router},
        responseType: ResponseType.plain,
        receiveTimeout: receiveTimeout,
      ),
      cancelToken: cancelToken,
    );
  }

  SearchSong _mapSong(Map<String, dynamic> json) {
    final fileName = json['FileName'] as String? ?? '';
    var title = (json['OriSongName'] as String? ?? '').trim();
    if (title.isEmpty) {
      title = fileName.contains(' - ')
          ? fileName.split(' - ').skip(1).join(' - ')
          : fileName;
    }

    final cover = (json['Image'] as String? ?? '').isNotEmpty
        ? json['Image'] as String
        : (json['AlbumImage'] as String? ?? '');

    final albumAudioId = json['MixSongID'];
    final albumId = json['AlbumID'];

    return SearchSong(
      id: json['FileHash'] as String? ?? '',
      title: title,
      artist: json['SingerName'] as String? ?? '未知歌手',
      album: json['AlbumName'] as String? ?? '',
      duration: Duration(seconds: (json['Duration'] as num?)?.toInt() ?? 0),
      coverUrl: _coverUrl(cover),
      extras: {
        ...qualitySizesExtras(
          standard: (json['FileSize'] as num?)?.toInt(),
          high:
              (json['HQFileSize'] as num?)?.toInt() ??
              _nestedFileSize(json['HQ']),
          lossless:
              (json['SQFileSize'] as num?)?.toInt() ??
              _nestedFileSize(json['SQ']),
        ),
        if (albumAudioId != null) 'albumAudioId': '$albumAudioId',
        if (albumId != null) 'albumId': '$albumId',
      },
    );
  }

  /// 搜索接口也把高音质信息放在 `HQ` / `SQ` 对象里。
  int? _nestedFileSize(Object? raw) {
    if (raw is! Map) {
      return null;
    }
    final size = raw['FileSize'];
    return size is num && size > 0 ? size.toInt() : null;
  }

  String? _coverUrl(String url) {
    if (url.isEmpty) {
      return null;
    }
    return url.replaceAll('{size}', '240').replaceFirst('http://', 'https://');
  }
}
