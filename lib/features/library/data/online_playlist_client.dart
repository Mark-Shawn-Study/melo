import '../../accounts/data/platform_account.dart';
import '../library_models.dart';
import 'library_codec.dart';
import 'online_playlist_models.dart';

/// 在线歌单数据源：携带本机保存的平台 Cookie 直连官方服务端。
abstract class OnlinePlaylistClient {
  Future<OnlinePlaylistPage> fetchPlaylists(
    PlatformAccount account, {
    int offset = 0,
    int limit = 50,
  });

  Future<OnlinePlaylistTrackPage> fetchTracks(
    PlatformAccount account,
    OnlinePlaylist playlist, {
    required int offset,
    required int limit,
  });

  /// 解析用户粘贴的歌单链接或歌单 ID，返回歌单元信息。
  ///
  /// 默认实现表示该平台暂不支持导入。
  Future<OnlinePlaylist> resolvePlaylist(
    PlatformAccount account,
    String address,
  ) {
    throw const OnlinePlaylistException('暂不支持导入该平台的在线歌单');
  }

  /// 顺序拉取歌单全部歌曲，供「保存至本地」与「播放全部」使用。
  ///
  /// [startOffset] 用于从已加载页之后继续拉取，避免重复请求首屏。
  Future<List<LibrarySong>> fetchAllTracks(
    PlatformAccount account,
    OnlinePlaylist playlist, {
    int startOffset = 0,
  }) async {
    final songs = <LibrarySong>[];
    final keys = <String>{};
    var offset = startOffset;
    const pageSize = 200;

    while (true) {
      final page = await fetchTracks(
        account,
        playlist,
        offset: offset,
        limit: pageSize,
      );
      for (final song in page.songs) {
        if (keys.add(librarySongKey(song))) {
          songs.add(song);
        }
      }
      if (!page.hasMore || page.songs.isEmpty || page.nextOffset <= offset) {
        break;
      }
      offset = page.nextOffset;
    }
    return songs;
  }
}

/// 在线歌单请求失败；[sessionExpired] 表示需要重新登录平台账号。
class OnlinePlaylistException implements Exception {
  const OnlinePlaylistException(this.message, {this.sessionExpired = false});

  final String message;
  final bool sessionExpired;

  @override
  String toString() => message;
}

int onlineInt(Object? value) {
  if (value is num) {
    return value.toInt();
  }
  return int.tryParse('$value') ?? 0;
}

String? onlineString(Object? value) {
  final text = value?.toString().trim() ?? '';
  return text.isEmpty ? null : text;
}
