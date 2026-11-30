import 'dart:convert';

import 'package:dio/dio.dart';

import '../../../../core/network/http_headers.dart';
import '../../../search/data/search_models.dart';
import '../lyrics_models.dart';
import 'eqrc_codec.dart';
import 'lyric_parser.dart';
import 'qq_session.dart';

/// QQ 音乐歌词：优先走 App 端 `musicu`（QIMEI + 匿名会话），
/// 失败时用网页端 EQRC / 逐行歌词兜底。
class QqLyricClient {
  QqLyricClient(this._dio) {
    _session = QqSessionClient(_dio);
  }

  final Dio _dio;
  late final QqSessionClient _session;

  static const _musicuUrl = 'https://u.y.qq.com/cgi-bin/musicu.fcg';
  static const _downloadUrl =
      'https://c.y.qq.com/qqmusic/fcgi-bin/lyric_download.fcg';
  static const _legacyUrl =
      'https://c.y.qq.com/lyric/fcgi-bin/fcg_query_lyric_new.fcg';
  static const _resolveUrl =
      'https://c.y.qq.com/v8/fcg-bin/fcg_play_single_song.fcg';

  DateTime? _musicuRetryAt;

  Future<Lyrics?> fetch(SearchSong song) async {
    // 三条路径并行：App 端逐字（带翻译/罗马音）、网页端 EQRC、逐行歌词。
    final (musicu, eqrc, legacy) = await (
      _fetchMusicu(song),
      _fetchEqrc(song),
      _fetchLegacyLyric(song),
    ).wait;

    if (musicu != null) {
      return musicu;
    }

    if (eqrc != null && eqrc.trim().isNotEmpty) {
      return LyricParser.build(
        wordRaw: eqrc,
        // QRC 的词时间与网易云 YRC 一样是绝对毫秒（不是相对行首）。
        wordOffsetBased: false,
        // QRC 的格式是「词(start,dur)」，文本在时间标签之前。
        wordTextBeforeTag: true,
        translationRaw: legacy?.translation,
        romanizationRaw: legacy?.romanization,
        source: _source(song, 'qrc'),
        song: song,
      );
    }

    if (legacy == null || legacy.lyric.trim().isEmpty) {
      return null;
    }
    return LyricParser.build(
      lineRaw: legacy.lyric,
      translationRaw: legacy.translation,
      romanizationRaw: legacy.romanization,
      source: _source(song, 'lrc'),
      song: song,
    );
  }

  /// App 端接口：QIMEI + 匿名会话 + PlayLyricInfo，返回带翻译/罗马音的 QRC。
  Future<Lyrics?> _fetchMusicu(SearchSong song) async {
    final retryAt = _musicuRetryAt;
    if (retryAt != null && DateTime.now().isBefore(retryAt)) {
      return null;
    }

    try {
      final sessionData = await _session.ensure();
      if (sessionData == null) {
        _musicuRetryAt = DateTime.now().add(const Duration(minutes: 10));
        return null;
      }

      final response = await _dio.post<String>(
        _musicuUrl,
        data: {
          'comm': _session.buildComm(
            sessionData.qimei,
            session: sessionData.session,
          ),
          'req_0': {
            'module': 'music.musichallSong.PlayLyricInfo',
            'method': 'GetPlayLyricInfo',
            'param': {
              'crypt': 1,
              'lrc_t': 0,
              'qrc': 1,
              'qrc_t': 0,
              'roma': 1,
              'roma_t': 0,
              'trans': 1,
              'trans_t': 0,
              'needSingingAnnotations': false,
              'type': 1,
              'ct': 11,
              'cv': 14090008,
              'songMid': song.id,
              'songId': int.tryParse('${song.extras['songId'] ?? ''}') ?? 0,
            },
          },
        },
        options: Options(
          headers: {
            'User-Agent': _session.userAgent,
            'Content-Type': Headers.jsonContentType,
          },
          responseType: ResponseType.plain,
          receiveTimeout: const Duration(seconds: 8),
          sendTimeout: const Duration(seconds: 8),
        ),
      );

      final body = _decode(response.data);
      final data = _extractData(body);
      if (data.isEmpty) {
        // 会话过期或接口拒绝时丢弃缓存，下一个请求重新建会话。
        final request = body['req_0'];
        final code = request is Map ? (request['code'] as num?)?.toInt() : null;
        if (code != null && code != 0) {
          _session.invalidate();
        }
        return null;
      }
      final lyric = data['lyric'] as String? ?? '';
      if (lyric.trim().isEmpty) {
        return null;
      }

      final xml = EqrcCodec.decryptHex(lyric);
      final qrc = xml == null ? null : _extractLyricContent(xml);
      if (qrc == null || qrc.trim().isEmpty) {
        return null;
      }

      return LyricParser.build(
        wordRaw: qrc,
        wordOffsetBased: false,
        wordTextBeforeTag: true,
        translationRaw: _decryptOptional(data['trans']),
        romanizationRaw: _decryptOptional(data['roma']),
        source: _source(song, 'qrc', version: 'musicu'),
        song: song,
      );
    } catch (_) {
      _musicuRetryAt = DateTime.now().add(const Duration(minutes: 2));
      return null;
    }
  }

  /// 下载并解密 EQRC，取出 `Lyric_1` 中的 QRC 文本。
  Future<String?> _fetchEqrc(SearchSong song) async {
    try {
      final songId = await _resolveSongId(song);
      if (songId == null) {
        return null;
      }

      final response = await _dio.get<String>(
        _downloadUrl,
        queryParameters: {
          'version': '15',
          'miniversion': '82',
          'lrctype': '4',
          'musicid': songId,
        },
        options: Options(
          headers: {
            'Referer': 'https://y.qq.com/portal/player.html',
            'Cookie': 'qqmusic_fromtag=66',
            'User-Agent': desktopUserAgent,
          },
          responseType: ResponseType.plain,
          receiveTimeout: const Duration(seconds: 8),
        ),
      );

      final hex = _extractCdata(response.data);
      if (hex == null) {
        return null;
      }
      final xml = EqrcCodec.decryptHex(hex);
      if (xml == null) {
        return null;
      }
      return _extractLyricContent(xml);
    } catch (_) {
      return null;
    }
  }

  /// `lrctype=4` 需要数字歌曲 ID；搜索结果的 extras 里没有时再补一次查询。
  Future<String?> _resolveSongId(SearchSong song) async {
    final cached = '${song.extras['songId'] ?? ''}'.trim();
    if (cached.isNotEmpty && cached != '0') {
      return cached;
    }

    try {
      final response = await _dio.get<String>(
        _resolveUrl,
        queryParameters: {
          'songmid': song.id,
          'format': 'json',
          'platform': 'yqq.json',
          'needNewCode': '0',
        },
        options: Options(
          headers: {
            'Referer': 'https://y.qq.com/',
            'User-Agent': desktopUserAgent,
          },
          responseType: ResponseType.plain,
          receiveTimeout: const Duration(seconds: 8),
        ),
      );

      final body = _decode(response.data);
      final data = body['data'];
      if (data is List && data.isNotEmpty && data.first is Map) {
        final id = (data.first as Map)['id'];
        if (id != null && '$id' != '0') {
          return '$id';
        }
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  /// 旧接口提供 Base64 的逐行 LRC，以及翻译/罗马音。
  Future<_QqLegacyLyric?> _fetchLegacyLyric(SearchSong song) async {
    try {
      final response = await _dio.get<String>(
        _legacyUrl,
        queryParameters: {
          'songmid': song.id,
          'format': 'json',
          'nobase64': '0',
          'g_tk': '5381',
          'loginUin': '0',
          'hostUin': '0',
          'inCharset': 'utf8',
          'outCharset': 'utf-8',
          'notice': '0',
          'platform': 'yqq.json',
          'needNewCode': '0',
          'pcachetime': '${DateTime.now().millisecondsSinceEpoch}',
        },
        options: Options(
          headers: {
            'Referer': 'https://y.qq.com/portal/player.html',
            'User-Agent': desktopUserAgent,
          },
          responseType: ResponseType.plain,
          receiveTimeout: const Duration(seconds: 8),
        ),
      );

      final body = _decode(response.data);
      if ((body['retcode'] as num?)?.toInt() != 0 &&
          (body['code'] as num?)?.toInt() != 0) {
        return null;
      }

      final lyric = _decodeBase64(body['lyric'] as String?);
      if (lyric == null || lyric.trim().isEmpty) {
        return null;
      }
      return _QqLegacyLyric(
        lyric: lyric,
        translation: _decodeBase64(body['trans'] as String?),
        romanization: _decodeBase64(body['roma'] as String?),
      );
    } catch (_) {
      return null;
    }
  }

  LyricsSource _source(SearchSong song, String format, {String? version}) {
    return LyricsSource(
      platform: 'qq',
      songId: song.id,
      format: format,
      sourceVersion: version ?? (format == 'qrc' ? 'eqrc' : null),
      fetchedAt: DateTime.now(),
    );
  }

  Map<String, dynamic> _extractData(Map<String, dynamic> body) {
    final request = body['req_0'];
    if (request is Map) {
      final data = request['data'];
      if (data is Map) {
        return Map<String, dynamic>.from(data);
      }
    }
    return const {};
  }

  /// App 端返回的 lyric/trans/roma 都是十六进制密文，使用 QQ 私有 DES 解密。
  String? _decryptOptional(Object? value) {
    if (value is! String || value.trim().isEmpty) {
      return null;
    }
    final text = EqrcCodec.decryptHex(value);
    if (text == null || text.trim().isEmpty) {
      return null;
    }
    if (text.contains('LyricContent=')) {
      return _extractLyricContent(text);
    }
    return text;
  }

  /// `lyric_download.fcg` 把 EQRC 放在 CDATA 里。
  String? _extractCdata(String? body) {
    if (body == null || body.isEmpty) {
      return null;
    }
    final match = RegExp(r'<!\[CDATA\[([0-9A-Fa-f]+)\]\]>').firstMatch(body);
    return match?.group(1);
  }

  /// 解密后的 XML 中，`LyricType="1"` 是主歌词。
  ///
  /// `LyricContent` 内部会出现未转义的英文引号（例如歌手名 `"Nicky Jam"`），
  /// 不能按 `[^"]*` 截取，否则歌词会在第一个引号处被截断，
  /// 只剩标题与 `Lyrics by` 这类版权行。这里匹配到属性结束的 `"/>`。
  String? _extractLyricContent(String xml) {
    final typed = RegExp(
      r'<Lyric_\d+\s+LyricType="1"\s+LyricContent="([\s\S]*?)"\s*/>',
    ).firstMatch(xml);
    final fallback = RegExp(r'LyricContent="([\s\S]*?)"\s*/>').firstMatch(xml);
    final match = typed ?? fallback;
    if (match == null) {
      return null;
    }
    return _unescapeXml(match.group(1)!);
  }

  static const _namedEntities = {
    'amp': '&',
    'lt': '<',
    'gt': '>',
    'quot': '"',
    'apos': "'",
  };

  String _unescapeXml(String raw) {
    return raw.replaceAllMapped(RegExp(r'&(#x?[0-9A-Fa-f]+|[a-zA-Z]+);'), (
      match,
    ) {
      final entity = match.group(1)!;
      if (entity.startsWith('#x') || entity.startsWith('#X')) {
        final code = int.tryParse(entity.substring(2), radix: 16);
        return code == null ? match.group(0)! : String.fromCharCode(code);
      }
      if (entity.startsWith('#')) {
        final code = int.tryParse(entity.substring(1));
        return code == null ? match.group(0)! : String.fromCharCode(code);
      }
      return _namedEntities[entity] ?? match.group(0)!;
    });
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

  String? _decodeBase64(String? value) {
    if (value == null || value.isEmpty) {
      return null;
    }
    try {
      return utf8.decode(base64Decode(value));
    } catch (_) {
      return value;
    }
  }
}

class _QqLegacyLyric {
  const _QqLegacyLyric({
    required this.lyric,
    this.translation,
    this.romanization,
  });

  final String lyric;
  final String? translation;
  final String? romanization;
}
