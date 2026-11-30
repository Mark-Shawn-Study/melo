import 'dart:convert';

import 'package:dio/dio.dart';

import '../../../../core/network/http_headers.dart';
import '../../../search/data/search_models.dart';
import '../lyrics_models.dart';
import 'lyric_parser.dart';

/// 网易云歌词：`/api/song/lyric/v1` 同时返回逐字 YRC、逐行 LRC 与翻译。
class NeteaseLyricClient {
  NeteaseLyricClient(this._dio);

  final Dio _dio;

  static const _url = 'https://music.163.com/api/song/lyric/v1';

  Future<Lyrics?> fetch(SearchSong song) async {
    try {
      final response = await _dio.post<String>(
        _url,
        data: {
          'id': song.id,
          'cp': 'false',
          'tv': 0,
          'lv': 0,
          'rv': 0,
          'kv': 0,
          'yv': 0,
          'ytv': 0,
          'yrv': 0,
        },
        options: Options(
          contentType: Headers.formUrlEncodedContentType,
          headers: {
            'Referer': 'https://music.163.com/',
            'User-Agent': desktopUserAgent,
          },
          responseType: ResponseType.plain,
        ),
      );

      final body = _decode(response.data);
      if ((body['code'] as num?)?.toInt() != 200) {
        return null;
      }

      final yrc = _lyricField(body, 'yrc');
      final lrc = _lyricField(body, 'lrc');
      if (yrc.isEmpty && lrc.isEmpty) {
        return null;
      }

      // 逐字翻译优先用 ytlrc，其次才是行级 tlyric。
      final wordTranslation = _lyricField(body, 'ytlrc');
      final lineTranslation = _lyricField(body, 'tlyric');
      final translation = wordTranslation.isNotEmpty
          ? wordTranslation
          : (lineTranslation.isNotEmpty ? lineTranslation : null);

      final romanization = _lyricField(body, 'yromalrc').isNotEmpty
          ? _lyricField(body, 'yromalrc')
          : _lyricField(body, 'romalrc');
      final format = yrc.isEmpty ? 'lrc' : 'yrc';
      final version = _fieldVersion(body, yrc.isEmpty ? 'lrc' : 'yrc');

      return LyricParser.build(
        wordRaw: yrc.isEmpty ? null : yrc,
        // 网易云 YRC 的词时间是绝对毫秒。
        wordOffsetBased: false,
        lineRaw: lrc.isEmpty ? null : lrc,
        translationRaw: translation,
        romanizationRaw: romanization.isEmpty ? null : romanization,
        source: LyricsSource(
          platform: 'netease',
          songId: song.id,
          format: format,
          sourceVersion: version,
          fetchedAt: DateTime.now(),
        ),
        song: song,
      );
    } catch (_) {
      return null;
    }
  }

  String _lyricField(Map<String, dynamic> body, String key) {
    final value = body[key];
    if (value is! Map) {
      return '';
    }
    return value['lyric'] as String? ?? '';
  }

  String? _fieldVersion(Map<String, dynamic> body, String key) {
    final value = body[key];
    if (value is! Map) {
      return null;
    }
    final version = value['version'];
    return version == null ? null : '$version';
  }

  Map<String, dynamic> _decode(String? body) {
    if (body == null || body.isEmpty) {
      return const {};
    }
    try {
      final decoded = jsonDecode(body);
      return decoded is Map<String, dynamic> ? decoded : const {};
    } on FormatException {
      return const {};
    }
  }
}
