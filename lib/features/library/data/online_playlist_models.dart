import '../../accounts/data/platform_account.dart';
import '../../search/data/search_platform.dart';
import '../library_models.dart';

/// 平台账号中的一个在线歌单。
class OnlinePlaylist {
  const OnlinePlaylist({
    required this.platform,
    required this.id,
    required this.title,
    required this.songCount,
    required this.creator,
    this.description = '',
    this.coverUrl,
    this.extras = const {},
  });

  final SearchPlatform platform;

  /// 平台内的歌单标识（网易云 id / QQ disstid / 酷狗 global_collection_id）。
  final String id;

  final String title;

  /// 平台侧的歌单描述；列表接口未返回时会在加载歌曲详情后补全。
  final String description;

  final int songCount;

  /// 「我创建」或收藏歌单的创建者昵称。
  final String creator;

  final String? coverUrl;

  /// 分页或详情接口需要的平台附加字段（如 QQ 的 dirid、酷狗的 listid）。
  final Map<String, String> extras;
}

/// 平台账号中的一页在线歌单。
class OnlinePlaylistPage {
  const OnlinePlaylistPage({
    required this.playlists,
    required this.hasMore,
    required this.nextOffset,
  });

  final List<OnlinePlaylist> playlists;

  final bool hasMore;

  /// 下一页应从哪个平台游标开始。
  final int nextOffset;
}

/// 某个平台账号的在线歌单加载状态。
class OnlineLibrarySnapshot {
  const OnlineLibrarySnapshot({
    required this.connected,
    this.playlists = const [],
    this.hasMore = false,
    this.nextOffset = 0,
    this.loadingMore = false,
    this.loadingAll = false,
    this.moreError,
  });

  /// 该平台是否已登录账号；未连接时展示引导态。
  final bool connected;

  final List<OnlinePlaylist> playlists;

  /// 是否还有下一页。
  final bool hasMore;

  /// 下一页的平台游标。
  final int nextOffset;

  /// 是否正在加载下一页。
  final bool loadingMore;

  /// 是否正在为搜索补齐全部歌单。
  final bool loadingAll;

  /// 加载下一页失败的原因；已有歌单仍然保留。
  final String? moreError;

  OnlineLibrarySnapshot copyWith({
    bool? connected,
    List<OnlinePlaylist>? playlists,
    bool? hasMore,
    int? nextOffset,
    bool? loadingMore,
    bool? loadingAll,
    String? moreError,
    bool clearMoreError = false,
  }) {
    return OnlineLibrarySnapshot(
      connected: connected ?? this.connected,
      playlists: playlists ?? this.playlists,
      hasMore: hasMore ?? this.hasMore,
      nextOffset: nextOffset ?? this.nextOffset,
      loadingMore: loadingMore ?? this.loadingMore,
      loadingAll: loadingAll ?? this.loadingAll,
      moreError: clearMoreError ? null : (moreError ?? this.moreError),
    );
  }
}

/// 在线歌单的一页歌曲。
class OnlinePlaylistTrackPage {
  const OnlinePlaylistTrackPage({
    required this.songs,
    required this.total,
    required this.hasMore,
    required this.nextOffset,
    this.description = '',
  });

  final List<LibrarySong> songs;

  /// 平台报告的歌曲总数。
  final int total;

  final bool hasMore;

  /// 下一次请求应从哪个位置开始；部分歌曲下架时它可能大于歌曲条数。
  final int nextOffset;

  /// 歌曲详情接口返回的歌单描述；列表接口已提供时可以为空。
  final String description;
}

/// 已登录的平台，按 [SearchPlatform.streamingPlatforms] 的固定顺序排列。
///
/// 在线歌单的平台切换只在这些平台之间轮转。
List<SearchPlatform> connectedOnlinePlatforms(
  Map<SearchPlatform, PlatformAccount> accounts,
) {
  return [
    for (final platform in SearchPlatform.streamingPlatforms)
      if (accounts.containsKey(platform)) platform,
  ];
}

/// 当前平台未登录时回落到第一个已登录平台。
SearchPlatform resolveOnlinePlatform(
  SearchPlatform current,
  Map<SearchPlatform, PlatformAccount> accounts,
) {
  final connected = connectedOnlinePlatforms(accounts);
  if (connected.isEmpty || connected.contains(current)) {
    return current;
  }
  return connected.first;
}
