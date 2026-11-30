import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/dio_provider.dart';
import '../../accounts/accounts_controller.dart';
import '../../accounts/data/kugou_auth_client.dart';
import '../../accounts/data/netease_auth_client.dart';
import '../../accounts/data/platform_account.dart';
import '../../accounts/data/qq_auth_client.dart';
import '../../search/data/search_platform.dart';
import '../library_models.dart';
import 'kugou_online_playlist_client.dart';
import 'netease_online_playlist_client.dart';
import 'online_playlist_client.dart';
import 'online_playlist_models.dart';
import 'playlist_link_parser.dart';
import 'qq_online_playlist_client.dart';

export 'online_playlist_models.dart';

/// 在线歌单仓库。
///
/// 歌单属于账号私有数据，客户端携带本机保存的平台 Cookie 直连官方服务端读取。
/// 接口调用方式参考工作区的 NeteaseCloudMusicApi / QQMusicApi（musicu）/ KuGouMusicApi。
class OnlineLibraryRepository {
  OnlineLibraryRepository(this._clients, this._dio);

  final Map<SearchPlatform, OnlinePlaylistClient> _clients;
  final Dio _dio;

  /// 歌曲页缓存：按下歌单卡片时预取首屏，详情页复用同一份结果。
  static const _trackCacheTtl = Duration(minutes: 5);
  static const _maxTrackCacheEntries = 24;
  final Map<String, _CachedTrackPage> _trackCache = {};
  final Map<String, Future<OnlinePlaylistTrackPage>> _trackRequests = {};

  OnlinePlaylistClient clientFor(SearchPlatform platform) {
    final client = _clients[platform];
    if (client == null) {
      throw const OnlinePlaylistException('暂不支持该平台');
    }
    return client;
  }

  Future<OnlinePlaylistPage> fetchPlaylists(
    SearchPlatform platform,
    PlatformAccount account, {
    int offset = 0,
    int limit = 50,
  }) {
    return clientFor(platform)
        .fetchPlaylists(account, offset: offset, limit: limit);
  }

  Future<OnlinePlaylistTrackPage> fetchTracks(
    PlatformAccount account,
    OnlinePlaylist playlist, {
    required int offset,
    required int limit,
  }) {
    final key = _trackKey(account, playlist, offset, limit);
    final cached = _trackCache[key];
    if (cached != null &&
        DateTime.now().difference(cached.fetchedAt) < _trackCacheTtl) {
      return Future.value(cached.page);
    }

    final pending = _trackRequests[key];
    if (pending != null) {
      return pending;
    }

    final future = clientFor(playlist.platform)
        .fetchTracks(account, playlist, offset: offset, limit: limit)
        .then((page) {
          _rememberTrackPage(key, page);
          return page;
        })
        .whenComplete(() {
          _trackRequests.remove(key);
        });
    _trackRequests[key] = future;
    return future;
  }

  /// 预取歌单首屏；详情页随后请求同一页时会复用 in-flight Future。
  void prefetchTracks(
    PlatformAccount account,
    OnlinePlaylist playlist, {
    int offset = 0,
    int limit = 50,
  }) {
    unawaited(
      fetchTracks(
        account,
        playlist,
        offset: offset,
        limit: limit,
      ).then<void>((_) {}, onError: (Object _) {}),
    );
  }

  void _rememberTrackPage(String key, OnlinePlaylistTrackPage page) {
    if (_trackCache.length >= _maxTrackCacheEntries) {
      _trackCache.remove(_trackCache.keys.first);
    }
    _trackCache[key] = _CachedTrackPage(page, DateTime.now());
  }

  static String _trackKey(
    PlatformAccount account,
    OnlinePlaylist playlist,
    int offset,
    int limit,
  ) {
    return '${playlist.platform.name}:${account.uid}:${playlist.id}:$offset:$limit';
  }

  /// 解析用户粘贴的歌单地址；短链会先跟随跳转再提取标识。
  Future<OnlinePlaylist> resolvePlaylist({
    required SearchPlatform platform,
    required PlatformAccount account,
    required String address,
  }) async {
    final trimmed = address.trim();
    if (trimmed.isEmpty) {
      throw const OnlinePlaylistException('请粘贴歌单链接或歌单 ID');
    }

    var id = parsePlaylistId(platform, trimmed);
    if (id == null) {
      for (final candidate in await _expandShareLink(trimmed)) {
        id = parsePlaylistId(platform, candidate);
        if (id != null) {
          break;
        }
      }
    }
    if (id == null) {
      throw OnlinePlaylistException('无法从${platform.label}链接中识别歌单，请检查后重试');
    }

    return clientFor(platform).resolvePlaylist(account, id);
  }

  /// 跟随分享短链，返回最终地址与落地页正文，供二次提取歌单标识。
  Future<List<String>> _expandShareLink(String text) async {
    final url = RegExp(r'''https?://[^\s"'<>]+''').firstMatch(text)?.group(0);
    if (url == null) {
      return const [];
    }
    try {
      final response = await _dio.get<String>(
        url,
        options: Options(
          followRedirects: true,
          maxRedirects: 5,
          responseType: ResponseType.plain,
          receiveTimeout: const Duration(seconds: 10),
          validateStatus: (_) => true,
        ),
      );
      final body = response.data ?? '';
      return [
        response.realUri.toString(),
        if (body.isNotEmpty) body.replaceAll(r'\/', '/'),
      ];
    } catch (_) {
      return const [];
    }
  }

  Future<List<LibrarySong>> fetchAllTracks(
    PlatformAccount account,
    OnlinePlaylist playlist, {
    int startOffset = 0,
  }) {
    return clientFor(playlist.platform)
        .fetchAllTracks(account, playlist, startOffset: startOffset);
  }
}

class _CachedTrackPage {
  const _CachedTrackPage(this.page, this.fetchedAt);

  final OnlinePlaylistTrackPage page;
  final DateTime fetchedAt;
}

final onlinePlaylistClientsProvider =
    Provider<Map<SearchPlatform, OnlinePlaylistClient>>((ref) {
      return {
        SearchPlatform.netease: NeteaseOnlinePlaylistClient(
          ref.watch(neteaseAuthClientProvider),
        ),
        SearchPlatform.qqMusic: QqOnlinePlaylistClient(
          ref.watch(qqAuthClientProvider),
        ),
        SearchPlatform.kugou: KugouOnlinePlaylistClient(
          ref.watch(kugouAuthClientProvider),
        ),
      };
    });

final onlineLibraryRepositoryProvider = Provider<OnlineLibraryRepository>(
  (ref) => OnlineLibraryRepository(
    ref.watch(onlinePlaylistClientsProvider),
    ref.watch(dioProvider),
  ),
);

/// 读取指定平台的在线歌单；未登录时返回未连接快照，不发起网络请求。
class OnlineLibraryController extends AsyncNotifier<OnlineLibrarySnapshot> {
  OnlineLibraryController(this.platform);

  final SearchPlatform platform;

  static const _pageSize = 50;

  /// 每次 build 递增；账号切换导致重建时，旧的加载结果会被丢弃。
  var _generation = 0;

  @override
  Future<OnlineLibrarySnapshot> build() async {
    _generation++;
    final account = ref.watch(
      accountsControllerProvider.select((state) => state.accounts[platform]),
    );
    if (account == null) {
      return const OnlineLibrarySnapshot(connected: false);
    }

    final page = await ref
        .watch(onlineLibraryRepositoryProvider)
        .fetchPlaylists(platform, account, offset: 0, limit: _pageSize);
    return OnlineLibrarySnapshot(
      connected: true,
      playlists: page.playlists,
      hasMore: page.hasMore,
      nextOffset: page.nextOffset,
    );
  }

  Future<void> loadMore() async {
    if (state.isLoading) {
      return;
    }
    final current = state.value;
    if (current == null ||
        !current.connected ||
        !current.hasMore ||
        current.loadingMore ||
        current.loadingAll) {
      return;
    }
    final account = ref.read(accountsControllerProvider).accounts[platform];
    if (account == null) {
      return;
    }

    final generation = _generation;
    state = AsyncData(
      current.copyWith(loadingMore: true, clearMoreError: true),
    );
    try {
      final page = await ref
          .read(onlineLibraryRepositoryProvider)
          .fetchPlaylists(
            platform,
            account,
            offset: current.nextOffset,
            limit: _pageSize,
          );
      if (!ref.mounted || generation != _generation) {
        return;
      }
      final latest = state.value ?? current;
      final seen = _keysOf(latest.playlists);
      state = AsyncData(
        latest.copyWith(
          playlists: [...latest.playlists, ..._unique(page.playlists, seen)],
          hasMore: page.hasMore,
          nextOffset: page.nextOffset,
          loadingMore: false,
          clearMoreError: true,
        ),
      );
    } catch (error) {
      if (!ref.mounted || generation != _generation) {
        return;
      }
      final latest = state.value ?? current;
      state = AsyncData(
        latest.copyWith(loadingMore: false, moreError: _message(error)),
      );
    }
  }

  /// 为搜索补齐全部歌单；加载过程中已到达的页会实时出现在结果里。
  Future<void> loadAll() async {
    if (state.isLoading) {
      return;
    }
    final current = state.value;
    if (current == null ||
        !current.connected ||
        !current.hasMore ||
        current.loadingMore ||
        current.loadingAll) {
      return;
    }
    final account = ref.read(accountsControllerProvider).accounts[platform];
    if (account == null) {
      return;
    }

    final generation = _generation;
    state = AsyncData(current.copyWith(loadingAll: true, clearMoreError: true));
    try {
      while (ref.mounted && generation == _generation) {
        final latest = state.value;
        if (latest == null || !latest.hasMore) {
          break;
        }
        final page = await ref
            .read(onlineLibraryRepositoryProvider)
            .fetchPlaylists(
              platform,
              account,
              offset: latest.nextOffset,
              limit: _pageSize,
            );
        if (!ref.mounted || generation != _generation) {
          return;
        }

        final seen = _keysOf(latest.playlists);
        final added = _unique(page.playlists, seen);
        final done =
            !page.hasMore ||
            page.playlists.isEmpty ||
            page.nextOffset <= latest.nextOffset;

        state = AsyncData(
          latest.copyWith(
            playlists: [...latest.playlists, ...added],
            hasMore: page.hasMore && !done,
            nextOffset: page.nextOffset,
            clearMoreError: true,
          ),
        );
        if (done) {
          break;
        }
      }
    } catch (error) {
      if (ref.mounted && generation == _generation) {
        final latest = state.value;
        if (latest != null) {
          state = AsyncData(latest.copyWith(moreError: _message(error)));
        }
      }
    } finally {
      if (ref.mounted && generation == _generation) {
        final latest = state.value;
        if (latest != null && latest.loadingAll) {
          state = AsyncData(latest.copyWith(loadingAll: false));
        }
      }
    }
  }

  static Set<String> _keysOf(List<OnlinePlaylist> playlists) {
    return {for (final item in playlists) '${item.platform.name}:${item.id}'};
  }

  static List<OnlinePlaylist> _unique(
    List<OnlinePlaylist> source,
    Set<String> seen,
  ) {
    final result = <OnlinePlaylist>[];
    for (final item in source) {
      if (seen.add('${item.platform.name}:${item.id}')) {
        result.add(item);
      }
    }
    return result;
  }

  static String _message(Object error) {
    return error is OnlinePlaylistException ? error.message : '在线歌单加载失败，请稍后重试';
  }
}

final onlineLibraryProvider =
    AsyncNotifierProvider.family<
      OnlineLibraryController,
      OnlineLibrarySnapshot,
      SearchPlatform
    >(OnlineLibraryController.new);
