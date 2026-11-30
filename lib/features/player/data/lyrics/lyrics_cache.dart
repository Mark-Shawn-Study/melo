import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/cache/cache_directories.dart';
import '../../../../core/logging/app_logger.dart';
import '../lyrics_models.dart';

/// 歌词缓存接口。
abstract interface class LyricsCache {
  Future<Lyrics?> read(String key);

  Future<void> write(String key, Lyrics lyrics);

  Future<void> remove(String key);

  Future<void> clear();
}

/// 文件歌词缓存：一首歌一个 JSON 文件，超过 [maxEntries] 时淘汰最旧文件。
class FileLyricsCache implements LyricsCache {
  FileLyricsCache({this.maxEntries = 200});

  final int maxEntries;

  Future<Directory>? _directory;

  /// 每写入若干次才做一次目录淘汰，避免每次写盘都全量 stat。
  static const _pruneInterval = 20;
  var _writesSincePrune = _pruneInterval;

  Future<Directory> get _dir => _directory ??= CacheDirectories.lyrics();

  @override
  Future<Lyrics?> read(String key) async {
    final file = await _fileFor(key);
    if (!await file.exists()) {
      return null;
    }

    try {
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map) {
        return null;
      }
      return Lyrics.fromJson(Map<String, dynamic>.from(decoded));
    } catch (error, stackTrace) {
      appLogger.e('读取歌词缓存失败', error: error, stackTrace: stackTrace);
      try {
        await file.delete();
      } catch (_) {
        // 缓存文件删除失败不影响本次读取结果。
      }
      return null;
    }
  }

  @override
  Future<void> write(String key, Lyrics lyrics) async {
    final file = await _fileFor(key);
    try {
      // 歌词随时可重新拉取，不需要同步落盘。
      await file.writeAsString(jsonEncode(lyrics.toJson()), flush: false);
      if (++_writesSincePrune >= _pruneInterval) {
        _writesSincePrune = 0;
        await _prune();
      }
    } catch (error, stackTrace) {
      appLogger.e('写入歌词缓存失败', error: error, stackTrace: stackTrace);
    }
  }

  @override
  Future<void> remove(String key) async {
    final file = await _fileFor(key);
    try {
      if (await file.exists()) {
        await file.delete();
      }
    } catch (error, stackTrace) {
      appLogger.e('删除歌词缓存失败', error: error, stackTrace: stackTrace);
    }
  }

  @override
  Future<void> clear() async {
    final directory = await _dir;
    if (!await directory.exists()) {
      return;
    }
    await for (final entity in directory.list(followLinks: false)) {
      try {
        await entity.delete(recursive: true);
      } catch (error, stackTrace) {
        appLogger.e('清除歌词缓存失败', error: error, stackTrace: stackTrace);
      }
    }
  }

  Future<File> _fileFor(String key) async {
    final directory = await _dir;
    if (!await directory.exists()) {
      await directory.create(recursive: true);
    }
    final name = sha256.convert(utf8.encode(key)).toString();
    return File('${directory.path}/$name.json');
  }

  /// 按文件修改时间淘汰超出上限的旧缓存。
  Future<void> _prune() async {
    final directory = await _dir;
    final files = <File>[];
    await for (final entity in directory.list(followLinks: false)) {
      if (entity is File) {
        files.add(entity);
      }
    }
    if (files.length <= maxEntries) {
      return;
    }

    final stats = <(File, DateTime)>[];
    for (final file in files) {
      try {
        stats.add((file, (await file.stat()).modified));
      } catch (_) {
        // 统计期间被删除的文件直接跳过。
      }
    }
    stats.sort((a, b) => a.$2.compareTo(b.$2));

    final removeCount = stats.length - maxEntries;
    for (var i = 0; i < removeCount; i++) {
      try {
        await stats[i].$1.delete();
      } catch (_) {
        // 淘汰失败不阻塞本次写入。
      }
    }
  }
}

final lyricsCacheProvider = Provider<LyricsCache>((ref) => FileLyricsCache());
