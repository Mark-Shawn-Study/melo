import '../../../search/data/search_models.dart';
import '../../../search/data/search_platform.dart';
import '../../../player/queue_models.dart';

/// 服务端歌曲池中的一条推荐。
class PoolRecommendation {
  const PoolRecommendation({
    required this.id,
    required this.platform,
    required this.song,
    required this.authorName,
    required this.authorUsername,
    required this.note,
  });

  factory PoolRecommendation.fromJson(Map<String, dynamic> json) {
    final platform = SearchPlatform.fromServerKey(json['platform'] as String?);
    if (platform == null) {
      throw const FormatException('未知的推荐平台');
    }
    final trackId = (json['trackId'] as String? ?? '').trim();
    final title = (json['title'] as String? ?? '').trim();
    if (trackId.isEmpty || title.isEmpty) {
      throw const FormatException('推荐歌曲信息不完整');
    }

    final author = json['author'] is Map
        ? Map<String, dynamic>.from(json['author'] as Map)
        : const <String, dynamic>{};
    final rawExtras = json['extras'];
    final extras = rawExtras is Map
        ? Map<String, dynamic>.from(rawExtras)
        : const <String, dynamic>{};
    final coverUrl = (json['coverUrl'] as String? ?? '').trim();

    return PoolRecommendation(
      id: json['id'] as String? ?? '',
      platform: platform,
      song: SearchSong(
        id: trackId,
        title: title,
        artist: (json['artist'] as String? ?? '').trim().isEmpty
            ? '未知歌手'
            : (json['artist'] as String).trim(),
        album: (json['album'] as String? ?? '').trim(),
        duration: Duration(
          milliseconds: (json['durationMs'] as num?)?.toInt() ?? 0,
        ),
        coverUrl: coverUrl.isEmpty ? null : coverUrl,
        extras: extras,
      ),
      authorName: (author['displayName'] as String? ?? '').trim(),
      authorUsername: (author['username'] as String? ?? '').trim(),
      note: (json['note'] as String? ?? '').trim(),
    );
  }

  final String id;
  final SearchPlatform platform;
  final SearchSong song;
  final String authorName;
  final String authorUsername;
  final String note;

  QueueTrack get track => (platform: platform, song: song);

  String get trackKey => '${platform.serverKey}:${song.id}';

  /// 卡片副标题中的推荐人文案。
  String get authorLabel {
    final name = authorName.isNotEmpty ? authorName : authorUsername;
    return name.isEmpty ? '一位 Melo 用户' : name;
  }
}
