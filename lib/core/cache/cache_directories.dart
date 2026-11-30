import 'dart:io';

import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:path_provider/path_provider.dart';

/// App 缓存目录约定。
///
/// 音频与歌词写入应用缓存目录；图片沿用 flutter_cache_manager 的临时目录，
/// 便于直接复用其清理能力。
abstract final class CacheDirectories {
  static Future<Directory> audio() => _appCacheSubdirectory('audio');

  static Future<Directory> lyrics() => _appCacheSubdirectory('lyrics');

  static Future<Directory> images() async {
    final temp = await getTemporaryDirectory();
    return Directory('${temp.path}/${DefaultCacheManager.key}');
  }

  static Future<Directory> _appCacheSubdirectory(String name) async {
    final base = await getApplicationCacheDirectory();
    final directory = Directory('${base.path}/$name');
    if (!await directory.exists()) {
      await directory.create(recursive: true);
    }
    return directory;
  }
}
