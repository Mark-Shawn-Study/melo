/// 统一后的搜索结果歌曲模型。
class SearchSong {
  const SearchSong({
    required this.id,
    required this.title,
    required this.artist,
    required this.album,
    required this.duration,
    this.coverUrl,
    this.extras = const {},
  });

  /// 平台内的歌曲标识（网易云 id / QQ songmid / 酷狗 FileHash）。
  final String id;
  final String title;
  final String artist;
  final String album;
  final Duration duration;
  final String? coverUrl;

  /// 换取播放直链所需的平台附加字段。
  final Map<String, dynamic> extras;
}

/// 把各音质的文件大小（字节）写入 [SearchSong.extras]。
///
/// 三个平台的搜索与在线歌单响应本身已经带有这些字段，随歌曲保存后
/// 播放页音质抽屉可以直接展示，不需要额外请求。键名与
/// `PlaybackQuality` 的枚举名保持一致。
Map<String, dynamic> qualitySizesExtras({
  int? standard,
  int? high,
  int? lossless,
}) {
  final sizes = <String, dynamic>{};
  if (standard != null && standard > 0) {
    sizes['standard'] = standard;
  }
  if (high != null && high > 0) {
    sizes['high'] = high;
  }
  if (lossless != null && lossless > 0) {
    sizes['lossless'] = lossless;
  }
  return sizes.isEmpty ? const {} : {'qualitySizes': sizes};
}

class SearchResultPage {
  const SearchResultPage({required this.songs, required this.hasMore});

  final List<SearchSong> songs;
  final bool hasMore;
}

class HotKeyword {
  const HotKeyword({required this.keyword});

  final String keyword;
}

class SearchException implements Exception {
  const SearchException(this.message);

  final String message;

  @override
  String toString() => message;
}
