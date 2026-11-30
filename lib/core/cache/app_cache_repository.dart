import 'dart:io';

import 'package:flutter/painting.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../logging/app_logger.dart';
import 'audio_cache_repository.dart';
import 'cache_directories.dart';

class CacheClearResult {
  const CacheClearResult({
    required this.clearedBytes,
    required this.keptActiveAudio,
  });

  final int clearedBytes;

  /// 是否保留了正在播放歌曲的音频缓存。
  final bool keptActiveAudio;
}

/// 统一统计与清除图片、歌词、音频三类缓存。
class AppCacheRepository {
  AppCacheRepository(this._audioCache);

  final AudioCacheRepository _audioCache;

  Future<int> totalSize() async {
    final audio = await _directorySize(await CacheDirectories.audio());
    final lyrics = await _directorySize(await CacheDirectories.lyrics());
    final images = await _directorySize(await CacheDirectories.images());
    return audio + lyrics + images;
  }

  Future<CacheClearResult> clearAll() async {
    final before = await totalSize();

    try {
      await DefaultCacheManager().emptyCache();
    } catch (error, stackTrace) {
      appLogger.e('清除图片缓存失败', error: error, stackTrace: stackTrace);
    }
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();

    await _clearDirectory(await CacheDirectories.lyrics());
    final keptActive = await _audioCache.clear();

    final after = await totalSize();
    return CacheClearResult(
      clearedBytes: before > after ? before - after : 0,
      keptActiveAudio: keptActive,
    );
  }

  static Future<int> _directorySize(Directory directory) async {
    if (!await directory.exists()) {
      return 0;
    }

    var size = 0;
    try {
      await for (final entity in directory.list(
        recursive: true,
        followLinks: false,
      )) {
        if (entity is File) {
          try {
            size += await entity.length();
          } catch (_) {
            // 文件可能在统计期间被删除，忽略即可。
          }
        }
      }
    } catch (error, stackTrace) {
      appLogger.e('统计缓存大小失败', error: error, stackTrace: stackTrace);
    }
    return size;
  }

  static Future<void> _clearDirectory(Directory directory) async {
    if (!await directory.exists()) {
      return;
    }
    await for (final entity in directory.list(followLinks: false)) {
      try {
        await entity.delete(recursive: true);
      } catch (error, stackTrace) {
        appLogger.e('清除缓存目录失败', error: error, stackTrace: stackTrace);
      }
    }
  }
}

/// 缓存大小的展示文案。
String formatCacheSize(int bytes) {
  if (bytes <= 0) {
    return '0 B';
  }

  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  var value = bytes.toDouble();
  var unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  return '${value.toStringAsFixed(value >= 100 ? 0 : 1)} ${units[unit]}';
}

final appCacheRepositoryProvider = Provider<AppCacheRepository>(
  (ref) => AppCacheRepository(ref.watch(audioCacheRepositoryProvider)),
);

/// 当前缓存总大小；清除后通过 `ref.invalidate` 重新统计。
final cacheUsageProvider = FutureProvider<int>(
  (ref) => ref.watch(appCacheRepositoryProvider).totalSize(),
);
