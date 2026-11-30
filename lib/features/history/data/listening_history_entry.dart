import '../../search/data/search_models.dart';
import '../../search/data/search_platform.dart';

/// 一条收听历史。
///
/// 只保存重新播放所需的歌曲信息，不依赖搜索页的临时状态；
/// [playCount] 与 [playedAt] 供「你的 REM」挑选久未播放的老歌使用，
/// 收听时长 / 完播 / 跳过用于判断用户对这首歌的真实偏好。
class ListeningHistoryEntry {
  const ListeningHistoryEntry({
    required this.platform,
    required this.song,
    required this.playedAt,
    this.firstPlayedAt,
    this.playCount = 1,
    this.totalListenedMs = 0,
    this.completedPlays = 0,
    this.skippedPlays = 0,
  });

  final SearchPlatform platform;
  final SearchSong song;

  /// 最近一次播放时间。
  final DateTime playedAt;

  /// 首次播放时间；旧数据没有该字段时回退到 [playedAt]。
  final DateTime? firstPlayedAt;

  /// 累计开始播放的次数。
  final int playCount;

  /// 累计真实收听时长，只统计播放位置的正常推进，不含拖动跳转。
  final int totalListenedMs;

  /// 完整听完的次数（自然播完，或收听到 90% 后才切走）。
  final int completedPlays;

  /// 明显提前切走的次数（收听不足 40%）。
  final int skippedPlays;

  /// 同一平台下同一首歌的唯一标识。
  String get key => '${platform.name}:${song.id}';

  DateTime get firstPlayedAtOrPlayedAt => firstPlayedAt ?? playedAt;

  /// 旧版本记录没有行为字段，此时按中性偏好处理。
  bool get hasListeningSignals =>
      totalListenedMs > 0 || completedPlays > 0 || skippedPlays > 0;

  /// 完播率；没有行为数据时取中性值，避免把老数据误判为不喜欢。
  double get completionRate {
    if (playCount <= 0) {
      return 0;
    }
    if (!hasListeningSignals) {
      return 0.6;
    }
    return (completedPlays / playCount).clamp(0.0, 1.0);
  }

  /// 跳过率；没有行为数据时为 0。
  double get skipRate {
    if (playCount <= 0 || !hasListeningSignals) {
      return 0;
    }
    return (skippedPlays / playCount).clamp(0.0, 1.0);
  }

  /// 实际收听总时长占「播放次数 × 歌曲时长」的比例。
  double get listenedRatio {
    final durationMs = song.duration.inMilliseconds;
    if (!hasListeningSignals || durationMs <= 0 || playCount <= 0) {
      return 0;
    }
    return (totalListenedMs / (durationMs * playCount)).clamp(0.0, 1.0);
  }

  ListeningHistoryEntry copyWith({
    SearchPlatform? platform,
    SearchSong? song,
    DateTime? playedAt,
    DateTime? firstPlayedAt,
    int? playCount,
    int? totalListenedMs,
    int? completedPlays,
    int? skippedPlays,
  }) {
    return ListeningHistoryEntry(
      platform: platform ?? this.platform,
      song: song ?? this.song,
      playedAt: playedAt ?? this.playedAt,
      firstPlayedAt: firstPlayedAt ?? this.firstPlayedAt,
      playCount: playCount ?? this.playCount,
      totalListenedMs: totalListenedMs ?? this.totalListenedMs,
      completedPlays: completedPlays ?? this.completedPlays,
      skippedPlays: skippedPlays ?? this.skippedPlays,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'platform': platform.name,
      'id': song.id,
      'title': song.title,
      'artist': song.artist,
      'album': song.album,
      'durationMs': song.duration.inMilliseconds,
      'coverUrl': song.coverUrl,
      'extras': song.extras,
      'playedAt': playedAt.toIso8601String(),
      'firstPlayedAt': firstPlayedAt?.toIso8601String(),
      'playCount': playCount,
      'totalListenedMs': totalListenedMs,
      'completedPlays': completedPlays,
      'skippedPlays': skippedPlays,
    };
  }

  /// 解析单条记录，字段缺失或平台失效时返回 null。
  static ListeningHistoryEntry? fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    if (id is! String || id.isEmpty) {
      return null;
    }

    SearchPlatform? platform;
    final platformName = json['platform'];
    for (final value in SearchPlatform.values) {
      if (value.name == platformName) {
        platform = value;
        break;
      }
    }
    if (platform == null) {
      return null;
    }

    final playedAt = DateTime.tryParse(json['playedAt'] as String? ?? '');
    if (playedAt == null) {
      return null;
    }

    final extras = <String, dynamic>{};
    final rawExtras = json['extras'];
    if (rawExtras is Map) {
      rawExtras.forEach((key, value) {
        if (key is String && value != null) {
          extras[key] = value;
        }
      });
    }

    return ListeningHistoryEntry(
      platform: platform,
      song: SearchSong(
        id: id,
        title: json['title'] as String? ?? '',
        artist: json['artist'] as String? ?? '未知歌手',
        album: json['album'] as String? ?? '',
        duration: Duration(
          milliseconds: (json['durationMs'] as num?)?.toInt() ?? 0,
        ),
        coverUrl: json['coverUrl'] as String?,
        extras: extras,
      ),
      playedAt: playedAt,
      firstPlayedAt: DateTime.tryParse(json['firstPlayedAt'] as String? ?? ''),
      playCount: (json['playCount'] as num?)?.toInt() ?? 1,
      totalListenedMs: (json['totalListenedMs'] as num?)?.toInt() ?? 0,
      completedPlays: (json['completedPlays'] as num?)?.toInt() ?? 0,
      skippedPlays: (json['skippedPlays'] as num?)?.toInt() ?? 0,
    );
  }
}
