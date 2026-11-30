import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/logging/app_logger.dart';
import '../../../../core/network/dio_provider.dart';
import '../../../search/data/search_models.dart';
import '../../../search/data/search_platform.dart';
import '../lyrics_models.dart';
import 'kugou_lyric_client.dart';
import 'lyric_parser.dart';
import 'lyrics_cache.dart';
import 'netease_lyric_client.dart';
import 'qq_lyric_client.dart';

/// 按平台获取歌词，并写入可替换的缓存。
class LyricsRepository {
  LyricsRepository(Dio dio, this._cache)
    : _dio = dio,
      _netease = NeteaseLyricClient(dio),
      _qq = QqLyricClient(dio),
      _kugou = KugouLyricClient(dio);

  final Dio _dio;
  final LyricsCache _cache;
  final NeteaseLyricClient _netease;
  final QqLyricClient _qq;
  final KugouLyricClient _kugou;

  /// 同一首歌的请求去重：预取与歌词页同时请求时只发一次。
  final _inFlight = <String, Future<Lyrics?>>{};

  /// 最近解析的歌词常驻内存，避免离开再进入歌词页时重复读盘与 JSON 解码。
  static const _memoryLimit = 8;
  final Map<String, Lyrics> _memory = {};

  Future<Lyrics?> fetch({
    required SearchPlatform platform,
    required SearchSong song,
  }) async {
    final key = _cacheKey(platform, song);
    final memory = _memory.remove(key);
    if (memory != null) {
      _memory[key] = memory;
      return memory;
    }

    final cached = await _cache.read(key);
    if (cached != null) {
      _remember(key, cached);
      return cached;
    }

    final pending = _inFlight[key];
    if (pending != null) {
      return pending;
    }

    final future = _fetch(platform: platform, song: song, key: key);
    _inFlight[key] = future;
    return future.whenComplete(() => _inFlight.remove(key));
  }

  void _remember(String key, Lyrics lyrics) {
    _memory
      ..remove(key)
      ..[key] = lyrics;
    if (_memory.length > _memoryLimit) {
      _memory.remove(_memory.keys.first);
    }
  }

  Future<Lyrics?> _fetch({
    required SearchPlatform platform,
    required SearchSong song,
    required String key,
  }) async {
    Lyrics? lyrics;
    try {
      lyrics = switch (platform) {
        SearchPlatform.netease => await _netease.fetch(song),
        SearchPlatform.qqMusic => await _qq.fetch(song),
        SearchPlatform.kugou => await _kugou.fetch(song),
        SearchPlatform.podcast => await _fetchPodcast(song),
      };
    } catch (error, stackTrace) {
      appLogger.e('获取歌词失败', error: error, stackTrace: stackTrace);
    }

    if (lyrics == null || lyrics.lines.isEmpty) {
      return null;
    }

    _remember(key, lyrics);
    await _cache.write(key, lyrics);
    return lyrics;
  }

  /// 播客歌词来自管理后台上传的歌词文件，可为普通 LRC 或逐字格式。
  Future<Lyrics?> _fetchPodcast(SearchSong song) async {
    final rawUrl = song.extras['lyricsUrl'];
    final url = rawUrl is String ? rawUrl.trim() : '';
    if (url.isEmpty) {
      return null;
    }

    try {
      final response = await _dio.get<List<int>>(
        url,
        options: Options(
          responseType: ResponseType.bytes,
          receiveTimeout: const Duration(seconds: 8),
        ),
      );
      final bytes = response.data;
      if (bytes == null || bytes.isEmpty || bytes.length > _maxLyricsBytes) {
        return null;
      }
      final text = utf8.decode(bytes, allowMalformed: true);
      return LyricParser.parseUploaded(
        text,
        source: LyricsSource(
          platform: SearchPlatform.podcast.name,
          songId: song.id,
          format: _lyricsFormat(url),
          fetchedAt: DateTime.now(),
        ),
        song: song,
      );
    } catch (error, stackTrace) {
      appLogger.e('获取播客歌词失败', error: error, stackTrace: stackTrace);
      return null;
    }
  }

  static const _maxLyricsBytes = 2 * 1024 * 1024;

  String _lyricsFormat(String url) {
    final path = Uri.tryParse(url)?.path.toLowerCase() ?? '';
    return path.endsWith('.yrc') ? 'yrc' : 'lrc';
  }

  String _cacheKey(SearchPlatform platform, SearchSong song) {
    if (platform == SearchPlatform.podcast) {
      final raw = song.extras['lyricsUrl'];
      final url = raw is String ? raw.trim() : '';
      return '${platform.name}:${song.id}:${_fingerprint(url)}';
    }
    return '${platform.name}:${song.id}';
  }

  /// 歌词文件被替换后需要换一个缓存键，避免继续展示旧歌词。
  String _fingerprint(String value) {
    var hash = 0x811c9dc5;
    for (final code in value.codeUnits) {
      hash ^= code;
      hash = (hash * 0x01000193) & 0xffffffff;
    }
    return hash.toRadixString(16);
  }
}

final lyricsRepositoryProvider = Provider<LyricsRepository>(
  (ref) =>
      LyricsRepository(ref.watch(dioProvider), ref.watch(lyricsCacheProvider)),
);
