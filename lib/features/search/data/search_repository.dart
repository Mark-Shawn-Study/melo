import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/network/dio_provider.dart';
import '../../../core/storage/preferences_provider.dart';
import 'platforms/kugou_search_client.dart';
import 'platforms/netease_search_client.dart';
import 'platforms/platform_search_client.dart';
import 'platforms/qq_search_client.dart';
import 'search_models.dart';
import 'search_platform.dart';

class SearchRepository {
  SearchRepository(this._dio, [this._preferences]);

  final Dio _dio;
  final SharedPreferencesAsync? _preferences;

  /// 热榜短期缓存：进入搜索页或切平台时优先复用，避免重复请求。
  static const _hotTtl = Duration(minutes: 10);

  /// 本地热榜最多展示 7 天；超时后等待网络，避免长期展示过期内容。
  static const _hotDiskTtl = Duration(days: 7);

  final Map<SearchPlatform, _HotCache> _hotCache = {};
  final Map<SearchPlatform, Future<List<HotKeyword>>> _hotPending = {};

  late final Map<SearchPlatform, PlatformSearchClient> _clients = {
    SearchPlatform.netease: NeteaseSearchClient(_dio),
    SearchPlatform.qqMusic: QqSearchClient(_dio),
    SearchPlatform.kugou: KugouSearchClient(_dio),
  };

  PlatformSearchClient clientFor(SearchPlatform platform) {
    final client = _clients[platform];
    if (client == null) {
      throw SearchException('${platform.label}暂不支持搜索');
    }
    return client;
  }

  /// 读取热榜缓存：内存优先，其次最近一次成功写入本地的结果。
  ///
  /// 返回值不保证新鲜，调用方应先展示它，再调用 [refreshHot] 静默刷新。
  Future<List<HotKeyword>?> cachedHot(SearchPlatform platform) async {
    final memory = _hotCache[platform];
    if (memory != null) {
      return memory.keywords;
    }

    final disk = await _readHotDisk(platform);
    if (disk != null) {
      _hotCache[platform] = disk;
      return disk.keywords;
    }
    return null;
  }

  /// 刷新热榜；10 分钟内已拉取过时直接复用，同一平台的并发请求合并。
  Future<List<HotKeyword>> refreshHot(SearchPlatform platform) {
    final cached = _hotCache[platform];
    if (cached != null &&
        DateTime.now().difference(cached.fetchedAt) < _hotTtl) {
      return Future.value(cached.keywords);
    }

    final pending = _hotPending[platform];
    if (pending != null) {
      return pending;
    }

    final future = _fetchHot(platform).whenComplete(() {
      _hotPending.remove(platform);
    });
    _hotPending[platform] = future;
    return future;
  }

  Future<List<HotKeyword>> _fetchHot(SearchPlatform platform) async {
    final keywords = await clientFor(platform).hotSearches();
    if (keywords.isNotEmpty) {
      final cache = _HotCache(keywords, DateTime.now());
      _hotCache[platform] = cache;
      unawaited(_writeHotDisk(platform, cache));
    }
    return keywords;
  }

  Future<_HotCache?> _readHotDisk(SearchPlatform platform) async {
    final preferences = _preferences;
    if (preferences == null) {
      return null;
    }
    try {
      final raw = await preferences
          .getString(_hotStorageKey(platform))
          .timeout(const Duration(milliseconds: 300));
      if (raw == null || raw.isEmpty) {
        return null;
      }
      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        return null;
      }
      final data = Map<String, dynamic>.from(decoded);
      final fetchedAtMs = (data['fetchedAt'] as num?)?.toInt();
      if (fetchedAtMs == null) {
        return null;
      }
      final fetchedAt = DateTime.fromMillisecondsSinceEpoch(fetchedAtMs);
      if (DateTime.now().difference(fetchedAt) > _hotDiskTtl) {
        return null;
      }
      final rawKeywords = data['keywords'];
      if (rawKeywords is! List) {
        return null;
      }
      final keywords = <HotKeyword>[];
      for (final item in rawKeywords) {
        if (item is String) {
          final value = item.trim();
          if (value.isNotEmpty) {
            keywords.add(HotKeyword(keyword: value));
          }
        }
      }
      if (keywords.isEmpty) {
        return null;
      }
      return _HotCache(keywords, fetchedAt);
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeHotDisk(SearchPlatform platform, _HotCache cache) async {
    final preferences = _preferences;
    if (preferences == null) {
      return;
    }
    try {
      await preferences.setString(
        _hotStorageKey(platform),
        jsonEncode({
          'fetchedAt': cache.fetchedAt.millisecondsSinceEpoch,
          'keywords': [for (final keyword in cache.keywords) keyword.keyword],
        }),
      );
    } catch (_) {
      // 本地缓存失败不影响热榜展示。
    }
  }

  static String _hotStorageKey(SearchPlatform platform) =>
      'search_hot_v1_${platform.name}';
}

class _HotCache {
  const _HotCache(this.keywords, this.fetchedAt);

  final List<HotKeyword> keywords;
  final DateTime fetchedAt;
}

final searchRepositoryProvider = Provider<SearchRepository>((ref) {
  SharedPreferencesAsync? preferences;
  try {
    preferences = ref.watch(preferencesProvider);
  } catch (_) {
    // 测试或平台插件不可用时退化为无本地热榜缓存。
  }
  return SearchRepository(ref.watch(dioProvider), preferences);
});
