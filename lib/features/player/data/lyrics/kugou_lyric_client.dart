import 'dart:convert';

import 'package:dio/dio.dart';

import '../../../search/data/platforms/kugou_signature.dart';
import '../../../search/data/search_models.dart';
import '../lyrics_models.dart';
import 'lyric_crypto.dart';
import 'lyric_parser.dart';

/// 酷狗歌词：先搜歌词 ID 与 accesskey，再下载 KRC（逐字）或 LRC。
class KugouLyricClient {
  KugouLyricClient(this._dio);

  final Dio _dio;

  static const _searchUrl = 'https://lyrics.kugou.com/v1/search';
  static const _downloadUrl = 'https://lyrics.kugou.com/download';

  Future<Lyrics?> fetch(SearchSong song) async {
    final candidate = await _search(song);
    if (candidate == null) {
      return null;
    }

    final krc = await _download(candidate, 'krc');
    if (krc != null) {
      final decoded = LyricCrypto.decryptKrc(krc);
      if (decoded != null && decoded.trim().isNotEmpty) {
        final lyrics = LyricParser.build(
          wordRaw: decoded,
          // 酷狗 KRC 的词时间是相对行首的偏移。
          wordOffsetBased: true,
          source: _source(song, candidate, 'krc'),
          song: song,
        );
        if (lyrics != null) {
          return lyrics;
        }
      }

      // 没有 KRC 时，content 可能是 Base64 的普通 LRC。
      final plain = _decodeBase64(krc);
      if (plain != null) {
        final lyrics = LyricParser.build(
          lineRaw: plain,
          source: _source(song, candidate, 'lrc'),
          song: song,
        );
        if (lyrics != null) {
          return lyrics;
        }
      }
    }

    final lrc = await _download(candidate, 'lrc');
    final plain = _decodeBase64(lrc);
    if (plain == null) {
      return null;
    }
    return LyricParser.build(
      lineRaw: plain,
      source: _source(song, candidate, 'lrc'),
      song: song,
    );
  }

  LyricsSource _source(
    SearchSong song,
    _KugouLyricCandidate candidate,
    String format,
  ) {
    return LyricsSource(
      platform: 'kugou',
      songId: song.id,
      format: format,
      sourceVersion: candidate.id,
      fetchedAt: DateTime.now(),
    );
  }

  Future<_KugouLyricCandidate?> _search(SearchSong song) async {
    try {
      final clientTime = KugouSignature.clientTime();
      final params = <String, String>{
        'album_audio_id': '${song.extras['albumAudioId'] ?? '0'}',
        'appid': KugouSignature.appId,
        'clientver': KugouSignature.clientVersion,
        'duration': '${song.duration.inMilliseconds}',
        'hash': song.id,
        'keyword': '',
        'lrctxt': '1',
        'man': 'no',
      };

      final response = await _dio.get<String>(
        _searchUrl,
        queryParameters: {...params, 'signature': KugouSignature.sign(params)},
        options: Options(
          headers: KugouSignature.headers(clientTime),
          responseType: ResponseType.plain,
        ),
      );

      final body = _decode(response.data);
      final candidates = body['candidates'];
      if (candidates is! List) {
        return null;
      }

      for (final item in candidates.whereType<Map>()) {
        final accessKey = item['accesskey'] as String? ?? '';
        final id = '${item['download_id'] ?? item['id'] ?? ''}';
        if (accessKey.isNotEmpty && id.isNotEmpty) {
          return _KugouLyricCandidate(id: id, accessKey: accessKey);
        }
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<String?> _download(
    _KugouLyricCandidate candidate,
    String format,
  ) async {
    try {
      final clientTime = KugouSignature.clientTime();
      final params = <String, String>{
        ...KugouSignature.defaultParams(clientTime),
        'ver': '1',
        'client': 'android',
        'id': candidate.id,
        'accesskey': candidate.accessKey,
        'fmt': format,
        'charset': 'utf8',
      };

      final response = await _dio.get<String>(
        _downloadUrl,
        queryParameters: {...params, 'signature': KugouSignature.sign(params)},
        options: Options(
          headers: KugouSignature.headers(clientTime),
          responseType: ResponseType.plain,
        ),
      );

      final body = _decode(response.data);
      if ((body['status'] as num?)?.toInt() != 200) {
        return null;
      }
      final content = body['content'] as String? ?? '';
      return content.isEmpty ? null : content;
    } catch (_) {
      return null;
    }
  }

  String? _decodeBase64(String? content) {
    if (content == null || content.isEmpty) {
      return null;
    }
    try {
      return utf8.decode(base64Decode(content));
    } catch (_) {
      return null;
    }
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

class _KugouLyricCandidate {
  const _KugouLyricCandidate({required this.id, required this.accessKey});

  final String id;
  final String accessKey;
}
