import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/network/dio_provider.dart';
import '../../../core/config/app_config.dart';
import '../../../core/storage/preferences_provider.dart';
import 'discover_carousel_models.dart';
import 'discover_mock.dart';

/// 首页轮播配置的数据源。
abstract interface class DiscoverCarouselRepository {
  Future<DiscoverCarouselConfig> fetch();
}

/// 本地模拟：返回与线上协议同构的 JSON 数据。
class MockDiscoverCarouselRepository implements DiscoverCarouselRepository {
  const MockDiscoverCarouselRepository();

  @override
  Future<DiscoverCarouselConfig> fetch() {
    return Future.value(
      DiscoverCarouselConfig.fromJson(mockDiscoverCarouselPayload),
    );
  }
}

/// 轮播配置的本地缓存。
///
/// 「缓存优先展示」与 OTA 请求共用同一份 JSON，避免首屏为了拿最新配置
/// 而等待网络；网络成功后再覆盖缓存。
class DiscoverCarouselCache {
  const DiscoverCarouselCache(this._preferences);

  static const storageKey = 'discover_carousel_config_v1';

  /// 本地缓存读取的安全上限，避免存储异常时阻塞首屏。
  static const _readTimeout = Duration(milliseconds: 300);

  final SharedPreferencesAsync? _preferences;

  Future<DiscoverCarouselConfig?> read() async {
    final preferences = _preferences;
    if (preferences == null) {
      return null;
    }
    try {
      final raw = await preferences.getString(storageKey).timeout(_readTimeout);
      if (raw == null || raw.isEmpty) {
        return null;
      }
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return DiscoverCarouselConfig.fromJson(decoded);
      }
      if (decoded is Map) {
        return DiscoverCarouselConfig.fromJson(
          Map<String, dynamic>.from(decoded),
        );
      }
    } catch (_) {
      // 缓存损坏时按没有缓存处理。
    }
    return null;
  }

  Future<void> write(Map<String, dynamic> payload) async {
    final preferences = _preferences;
    if (preferences == null) {
      return;
    }
    try {
      await preferences.setString(storageKey, jsonEncode(payload));
    } catch (_) {
      // 缓存失败不影响本次 OTA 配置。
    }
  }
}

/// 从 melo-server 的 OTA 接口读取轮播配置。
///
/// 成功时写入本地缓存；服务端不可达时优先使用上次成功下发的配置，
/// 从未成功过的设备再回退到内置示例，避免首页轮播直接消失。
class RemoteDiscoverCarouselRepository implements DiscoverCarouselRepository {
  RemoteDiscoverCarouselRepository(this._dio, this._cache);

  final Dio _dio;
  final DiscoverCarouselCache _cache;

  @override
  Future<DiscoverCarouselConfig> fetch() async {
    try {
      final base = AppConfig.meloServerBaseUrl;
      final response = await _dio.get<Map<String, dynamic>>(
        '$base/api/v1/discover/carousel',
        options: Options(receiveTimeout: const Duration(seconds: 5)),
      );
      final payload = response.data;
      if (payload == null || payload.isEmpty) {
        throw const FormatException('轮播配置为空');
      }
      unawaited(_cache.write(payload));
      return DiscoverCarouselConfig.fromJson(payload);
    } catch (_) {
      final cached = await _cache.read();
      if (cached != null) {
        return cached;
      }
      return DiscoverCarouselConfig.fromJson(mockDiscoverCarouselPayload);
    }
  }
}

final discoverCarouselCacheProvider = Provider<DiscoverCarouselCache>((ref) {
  SharedPreferencesAsync? preferences;
  try {
    preferences = ref.watch(preferencesProvider);
  } catch (_) {
    // 测试或平台插件不可用时退化为无缓存，不阻塞首页。
  }
  return DiscoverCarouselCache(preferences);
});

final discoverCarouselRepositoryProvider = Provider<DiscoverCarouselRepository>(
  (ref) => RemoteDiscoverCarouselRepository(
    ref.watch(dioProvider),
    ref.watch(discoverCarouselCacheProvider),
  ),
);

/// 首页轮播的 OTA 配置。
///
/// 有本地缓存时立即展示，再在后台静默刷新；只有首次安装才等待网络。
class DiscoverCarouselController extends AsyncNotifier<DiscoverCarouselConfig> {
  var _generation = 0;
  var _disposed = false;

  @override
  Future<DiscoverCarouselConfig> build() async {
    _disposed = false;
    final generation = ++_generation;
    ref.onDispose(() => _disposed = true);

    final cache = ref.watch(discoverCarouselCacheProvider);
    final repository = ref.watch(discoverCarouselRepositoryProvider);
    final cached = await cache.read();
    if (cached != null) {
      unawaited(_refresh(repository, generation));
      return cached;
    }

    return repository.fetch();
  }

  Future<void> _refresh(
    DiscoverCarouselRepository repository,
    int generation,
  ) async {
    // 让 build 先把缓存状态提交出去，再在后台静默刷新。
    await Future<void>.delayed(Duration.zero);
    if (_disposed || generation != _generation) {
      return;
    }
    try {
      final fresh = await repository.fetch();
      if (_disposed || generation != _generation) {
        return;
      }
      state = AsyncData(fresh);
    } catch (_) {
      // 保留已展示的缓存。
    }
  }
}

final discoverCarouselConfigProvider =
    AsyncNotifierProvider<DiscoverCarouselController, DiscoverCarouselConfig>(
      DiscoverCarouselController.new,
    );
