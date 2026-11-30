import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../logging/app_logger.dart';
import 'cache_directories.dart';

/// 已缓存的音频文件及其元数据。
class CachedAudio {
  const CachedAudio({
    required this.platform,
    required this.songId,
    required this.quality,
    required this.file,
    required this.format,
    required this.size,
    required this.cachedAt,
  });

  final String platform;
  final String songId;
  final String quality;
  final File file;
  final String? format;
  final int size;
  final DateTime cachedAt;
}

/// 音频缓存仓库。
///
/// 同一首歌的不同音质各自保存为一个文件，索引以「平台:歌曲:音质」为键。
/// 播放前先查索引，命中即可离线播放；未命中再请求直链并边播边存。
class AudioCacheRepository {
  AudioCacheRepository({Future<Directory> Function()? directoryProvider})
    : _directoryProvider = directoryProvider ?? CacheDirectories.audio;

  static const _indexFileName = 'index_v1.json';
  static const _indexSchema = 1;

  final Future<Directory> Function() _directoryProvider;
  final _entries = <String, _AudioEntry>{};

  Directory? _directory;
  Future<void>? _loaded;
  Future<void> _writeQueue = Future.value();

  _ActiveAudio? _active;

  Future<Directory> _dir() async {
    final directory = _directory ??= await _directoryProvider();
    if (!await directory.exists()) {
      await directory.create(recursive: true);
    }
    return directory;
  }

  Future<void> _ensureLoaded() => _loaded ??= _loadIndex();

  Future<void> _loadIndex() async {
    final directory = await _dir();
    final file = File('${directory.path}/$_indexFileName');
    if (!await file.exists()) {
      return;
    }

    try {
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map) {
        return;
      }
      final rawEntries = decoded['entries'];
      if (rawEntries is! Map) {
        return;
      }
      for (final item in rawEntries.entries) {
        final key = item.key;
        final value = item.value;
        if (key is! String || value is! Map) {
          continue;
        }
        final entry = _AudioEntry.fromJson(value);
        if (entry != null) {
          _entries[key] = entry;
        }
      }
    } catch (error, stackTrace) {
      appLogger.e('读取音频缓存索引失败', error: error, stackTrace: stackTrace);
      _entries.clear();
    }
  }

  /// 查找指定音质的缓存；文件缺失或为空时自动清理索引项。
  Future<CachedAudio?> find({
    required String platform,
    required String songId,
    required String quality,
  }) async {
    await _ensureLoaded();
    final key = _key(platform, songId, quality);
    final entry = _entries[key];
    if (entry == null) {
      return null;
    }

    final cached = await _resolveEntry(entry);
    if (cached == null) {
      _entries.remove(key);
      await _persist();
    }
    return cached;
  }

  /// 查找该歌曲任意可用音质，优先返回更高音质。
  ///
  /// 用于在线换取直链失败时的离线兜底。
  Future<CachedAudio?> findAny({
    required String platform,
    required String songId,
  }) async {
    await _ensureLoaded();
    final candidates =
        [
          for (final item in _entries.entries)
            if (item.value.platform == platform && item.value.songId == songId)
              item,
        ]..sort(
          (a, b) =>
              _qualityRank(b.value.quality)
                  .compareTo(_qualityRank(a.value.quality)),
        );

    var changed = false;
    for (final item in candidates) {
      final cached = await _resolveEntry(item.value);
      if (cached != null) {
        if (changed) {
          await _persist();
        }
        return cached;
      }
      _entries.remove(item.key);
      changed = true;
    }
    if (changed) {
      await _persist();
    }
    return null;
  }

  /// 为待下载的歌曲分配缓存文件。
  ///
  /// 只保证父目录存在，不创建文件，避免被误判为已缓存。
  Future<File> fileFor({
    required String platform,
    required String songId,
    required String quality,
    String? format,
    String? url,
  }) async {
    await _ensureLoaded();
    final directory = await _dir();
    final key = _key(platform, songId, quality);
    final digest = sha256.convert(utf8.encode(key)).toString();
    final file = File('${directory.path}/$digest${_extension(format, url)}');

    // 同一音质重新解析出不同格式时，清理旧文件，避免留下孤立缓存。
    final existing = _entries[key];
    if (existing != null && existing.fileName != _fileName(file)) {
      await _deleteFile(File('${directory.path}/${existing.fileName}'));
      _entries.remove(key);
      await _persist();
    }

    _active = _ActiveAudio(
      platform: platform,
      songId: songId,
      quality: quality,
      file: file,
      format: format,
    );
    return file;
  }

  /// 下载完成后登记到索引。
  Future<void> register({
    required String platform,
    required String songId,
    required String quality,
    required File file,
    String? format,
  }) async {
    // 进度到 100% 时 .part 可能尚未重命名为正式文件，短暂等待。
    for (var attempt = 0; attempt < 20; attempt++) {
      if (await file.exists()) {
        break;
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    if (!await file.exists()) {
      return;
    }

    try {
      final size = await file.length();
      if (size <= 0) {
        return;
      }
      await _ensureLoaded();
      _entries[_key(platform, songId, quality)] = _AudioEntry(
        platform: platform,
        songId: songId,
        quality: quality,
        fileName: _fileName(file),
        format: format,
        size: size,
        cachedAt: DateTime.now(),
      );
      await _persist();
    } catch (error, stackTrace) {
      appLogger.e('登记音频缓存失败', error: error, stackTrace: stackTrace);
    }
  }

  /// 标记当前播放的缓存文件，清除缓存时会保留它。
  void markActive(CachedAudio cached) {
    _active = _ActiveAudio(
      platform: cached.platform,
      songId: cached.songId,
      quality: cached.quality,
      file: cached.file,
      format: cached.format,
    );
  }

  /// 删除一条缓存（文件 + 索引）。
  Future<void> remove(CachedAudio cached) async {
    await _ensureLoaded();
    _entries.remove(_key(cached.platform, cached.songId, cached.quality));
    await _deleteFile(cached.file);
    await _persist();
  }

  /// 清除音频缓存，默认保留当前歌曲。
  ///
  /// 返回是否保留了当前歌曲的文件。
  Future<bool> clear({bool keepActive = true}) async {
    await _ensureLoaded();
    final directory = await _dir();
    final active = keepActive ? _active : null;
    final activeName = active == null ? null : _fileName(active.file);
    var kept = false;

    await for (final entity in directory.list(followLinks: false)) {
      final name = entity.uri.pathSegments.last;
      if (name == _indexFileName) {
        continue;
      }
      if (activeName != null &&
          (name == activeName || name.startsWith('$activeName.'))) {
        kept = true;
        continue;
      }
      try {
        await entity.delete(recursive: true);
      } catch (error, stackTrace) {
        appLogger.e('删除音频缓存失败', error: error, stackTrace: stackTrace);
      }
    }

    final staleKeys = <String>[];
    for (final item in _entries.entries) {
      if (!await File('${directory.path}/${item.value.fileName}').exists()) {
        staleKeys.add(item.key);
      }
    }
    for (final key in staleKeys) {
      _entries.remove(key);
    }

    if (active != null && await active.file.exists()) {
      final key = _key(active.platform, active.songId, active.quality);
      if (!_entries.containsKey(key)) {
        try {
          final size = await active.file.length();
          if (size > 0) {
            _entries[key] = _AudioEntry(
              platform: active.platform,
              songId: active.songId,
              quality: active.quality,
              fileName: _fileName(active.file),
              format: active.format,
              size: size,
              cachedAt: DateTime.now(),
            );
          }
        } catch (_) {
          // 文件可能在清理期间被删除，忽略即可。
        }
      }
    }

    await _persist();
    return kept;
  }

  /// 按缓存时间从旧到新删除，直到总量不超过 [maxBytes]。
  ///
  /// 正在播放的音频始终保留；返回实际释放的字节数。
  Future<int> trimToLimit(int maxBytes) async {
    if (maxBytes <= 0) {
      return 0;
    }

    await _ensureLoaded();
    final directory = await _dir();
    final activeKey = _active == null
        ? null
        : _key(_active!.platform, _active!.songId, _active!.quality);

    var total = _entries.values.fold<int>(0, (sum, entry) => sum + entry.size);
    if (total <= maxBytes) {
      return 0;
    }

    final candidates =
        _entries.entries.where((item) => item.key != activeKey).toList()
          ..sort((a, b) => a.value.cachedAt.compareTo(b.value.cachedAt));

    var released = 0;
    for (final item in candidates) {
      if (total <= maxBytes) {
        break;
      }
      await _deleteFile(File('${directory.path}/${item.value.fileName}'));
      _entries.remove(item.key);
      total -= item.value.size;
      released += item.value.size;
    }

    if (released > 0) {
      await _persist();
    }
    return released;
  }

  Future<CachedAudio?> _resolveEntry(_AudioEntry entry) async {
    final directory = await _dir();
    final file = File('${directory.path}/${entry.fileName}');
    try {
      if (!await file.exists()) {
        return null;
      }
      final size = await file.length();
      if (size <= 0) {
        await file.delete();
        return null;
      }
      return CachedAudio(
        platform: entry.platform,
        songId: entry.songId,
        quality: entry.quality,
        file: file,
        format: entry.format,
        size: size,
        cachedAt: entry.cachedAt,
      );
    } catch (error, stackTrace) {
      appLogger.e('读取音频缓存失败', error: error, stackTrace: stackTrace);
      return null;
    }
  }

  Future<void> _deleteFile(File file) async {
    for (final path in [file.path, '${file.path}.part', '${file.path}.mime']) {
      try {
        final target = File(path);
        if (await target.exists()) {
          await target.delete();
        }
      } catch (error, stackTrace) {
        appLogger.e('删除音频缓存文件失败', error: error, stackTrace: stackTrace);
      }
    }
  }

  Future<void> _persist() {
    final snapshot = <String, dynamic>{
      'schema': _indexSchema,
      'entries': {
        for (final item in _entries.entries) item.key: item.value.toJson(),
      },
    };
    _writeQueue = _writeQueue.then((_) async {
      try {
        final directory = await _dir();
        final file = File('${directory.path}/$_indexFileName');
        // 索引只是可重建的缓存元数据，不需要每首歌都同步落盘。
        await file.writeAsString(jsonEncode(snapshot), flush: false);
      } catch (error, stackTrace) {
        appLogger.e('写入音频缓存索引失败', error: error, stackTrace: stackTrace);
      }
    });
    return _writeQueue;
  }

  static String _key(String platform, String songId, String quality) =>
      '$platform:$songId:$quality';

  static String _fileName(File file) => file.uri.pathSegments.last;

  static int _qualityRank(String quality) => switch (quality) {
    'lossless' => 3,
    'high' => 2,
    'standard' => 1,
    _ => 0,
  };

  static String _extension(String? format, String? url) {
    final normalized = format?.toLowerCase().replaceAll(
      RegExp('[^a-z0-9]'),
      '',
    );
    if (normalized != null && normalized.isNotEmpty && normalized.length <= 5) {
      return '.$normalized';
    }

    final path = url == null ? null : Uri.tryParse(url)?.path;
    final extension = path?.split('.').last.toLowerCase();
    if (extension != null &&
        extension.length <= 5 &&
        RegExp(r'^[a-z0-9]+$').hasMatch(extension)) {
      return '.$extension';
    }
    return '.mp3';
  }
}

class _ActiveAudio {
  const _ActiveAudio({
    required this.platform,
    required this.songId,
    required this.quality,
    required this.file,
    required this.format,
  });

  final String platform;
  final String songId;
  final String quality;
  final File file;
  final String? format;
}

class _AudioEntry {
  const _AudioEntry({
    required this.platform,
    required this.songId,
    required this.quality,
    required this.fileName,
    required this.format,
    required this.size,
    required this.cachedAt,
  });

  final String platform;
  final String songId;
  final String quality;
  final String fileName;
  final String? format;
  final int size;
  final DateTime cachedAt;

  Map<String, dynamic> toJson() {
    return {
      'platform': platform,
      'songId': songId,
      'quality': quality,
      'file': fileName,
      if (format != null && format!.isNotEmpty) 'format': format,
      'size': size,
      'cachedAt': cachedAt.millisecondsSinceEpoch,
    };
  }

  static _AudioEntry? fromJson(Map<dynamic, dynamic> json) {
    final platform = json['platform'];
    final songId = json['songId'];
    final quality = json['quality'];
    final fileName = json['file'];
    if (platform is! String ||
        platform.isEmpty ||
        songId is! String ||
        songId.isEmpty ||
        quality is! String ||
        quality.isEmpty ||
        fileName is! String ||
        fileName.isEmpty) {
      return null;
    }
    final format = json['format'];
    return _AudioEntry(
      platform: platform,
      songId: songId,
      quality: quality,
      fileName: fileName,
      format: format is String && format.isNotEmpty ? format : null,
      size: (json['size'] as num?)?.toInt() ?? 0,
      cachedAt: DateTime.fromMillisecondsSinceEpoch(
        (json['cachedAt'] as num?)?.toInt() ?? 0,
      ),
    );
  }
}

final audioCacheRepositoryProvider = Provider<AudioCacheRepository>(
  (ref) => AudioCacheRepository(),
);
