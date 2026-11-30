import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/melo_exception.dart';
import '../../accounts/accounts_controller.dart';
import '../../search/data/search_models.dart';
import '../../search/data/search_platform.dart';
import 'direct_song_clients.dart';
import 'playback_quality.dart';
import 'playback_source.dart';

/// 播放直链仓库。
///
/// 主流平台由客户端携带本机登录的对应平台账号直连官方接口换取直链；
/// 播客音频托管在 Melo 服务端，直接使用服务端下发的地址。
class SongUrlRepository {
  SongUrlRepository(this._ref);

  final Ref _ref;

  /// 直链短期缓存：同一首歌短时间内重播（如返回上一首、切歌来回）
  /// 不必再走一遍平台签名与网络请求。平台直链本身带有效期，这里只缓存
  /// 很短的时间。
  static const _cacheTtl = Duration(minutes: 3);
  static const _maxCacheEntries = 64;
  final Map<String, _CachedSource> _cache = {};

  Future<PlaybackSource> resolve({
    required SearchPlatform platform,
    required SearchSong song,
    required PlaybackQuality quality,
  }) async {
    // 播客音频由服务端管理后台直接上传，客户端拿到公网地址即可播放，
    // 不经过平台账号与音质参数。
    if (platform == SearchPlatform.podcast) {
      return _resolvePodcast(song: song);
    }

    final key = '${platform.serverKey}:${song.id}:${quality.name}';
    final cached = _cache[key];
    if (cached != null &&
        DateTime.now().difference(cached.resolvedAt) < _cacheTtl) {
      return cached.source;
    }

    final source = await _resolveDirect(
      platform: platform,
      song: song,
      quality: quality,
    );
    if (_cache.length >= _maxCacheEntries) {
      _cache.remove(_cache.keys.first);
    }
    _cache[key] = _CachedSource(source, DateTime.now());
    return source;
  }

  PlaybackSource _resolvePodcast({required SearchSong song}) {
    final raw = song.extras['audioUrl'];
    final url = raw is String ? raw.trim() : '';
    if (url.isEmpty) {
      throw const MeloException('PODCAST_AUDIO_MISSING', '该节目暂无音频');
    }
    return PlaybackSource(
      url: url,
      quality: PlaybackQuality.standard
          .variantFor(SearchPlatform.podcast)
          .param,
      format: _audioFormatFromUrl(url),
      headers: const {},
    );
  }

  String? _audioFormatFromUrl(String url) {
    final path = Uri.tryParse(url)?.path.toLowerCase() ?? '';
    for (final extension in const ['mp3', 'flac', 'm4a', 'aac', 'ogg', 'wav']) {
      if (path.endsWith('.$extension')) {
        return extension;
      }
    }
    return null;
  }

  Future<PlaybackSource> _resolveDirect({
    required SearchPlatform platform,
    required SearchSong song,
    required PlaybackQuality quality,
  }) async {
    var state = _ref.read(accountsControllerProvider);
    if (!state.loaded) {
      await _ref.read(accountsControllerProvider.notifier).ensureLoaded();
      state = _ref.read(accountsControllerProvider);
    }
    final account = state.accounts[platform];
    if (account == null) {
      throw MeloException(
        'PLATFORM_ACCOUNT_REQUIRED',
        '请先在账号页登录${platform.label}账号',
      );
    }

    final client = _ref.read(directSongClientsProvider)[platform];
    if (client == null) {
      throw const MeloException('UNSUPPORTED_PLATFORM', '暂不支持该平台');
    }

    MeloException? lastError;
    for (final variant in quality.variantsFor(platform)) {
      try {
        return await client.resolve(
          account: account,
          id: song.id,
          quality: variant,
          extras: song.extras,
        );
      } on MeloException catch (error) {
        // 登录失效类错误直接抛给用户，音质不可用则继续尝试下一档。
        if (error.code == 'PLATFORM_SESSION_EXPIRED' ||
            error.code == 'PLATFORM_ACCOUNT_REQUIRED') {
          rethrow;
        }
        lastError = error;
      }
    }
    throw lastError ?? const MeloException('NO_PLAYABLE_URL', '该歌曲暂无可播放地址');
  }
}

final songUrlRepositoryProvider = Provider<SongUrlRepository>(
  (ref) => SongUrlRepository(ref),
);

class _CachedSource {
  const _CachedSource(this.source, this.resolvedAt);

  final PlaybackSource source;
  final DateTime resolvedAt;
}
