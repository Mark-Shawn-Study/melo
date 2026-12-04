import '../../../library/data/library_codec.dart';
import '../../../search/data/search_models.dart';
import '../../../search/data/search_platform.dart';

/// 本地日期键，用于保证「每天一份固定推荐」。
String dailyRecommendationDateKey(DateTime time) {
  final month = time.month.toString().padLeft(2, '0');
  final day = time.day.toString().padLeft(2, '0');
  return '${time.year}-$month-$day';
}

/// 每日推荐中的一首歌，附带推荐理由与打分。
class RecommendedTrack {
  const RecommendedTrack({
    required this.platform,
    required this.song,
    required this.score,
    required this.reason,
  });

  final SearchPlatform platform;
  final SearchSong song;
  final double score;
  final String reason;

  String get key => librarySongKey((platform: platform, song: song));

  Map<String, dynamic> toJson() {
    return {
      ...librarySongToJson((platform: platform, song: song)),
      'score': score,
      'reason': reason,
    };
  }

  static RecommendedTrack? fromJson(Object? raw) {
    if (raw is! Map) {
      return null;
    }
    final song = librarySongFromJson(raw);
    if (song == null) {
      return null;
    }
    return RecommendedTrack(
      platform: song.platform,
      song: song.song,
      score: (raw['score'] as num?)?.toDouble() ?? 0,
      reason: raw['reason'] as String? ?? '值得重温',
    );
  }
}

/// 某一天生成的推荐结果。
class DailyRecommendation {
  const DailyRecommendation({
    required this.generatedAt,
    required this.tracks,
    this.isFallback = false,
  });

  final DateTime generatedAt;
  final List<RecommendedTrack> tracks;

  /// 是否为服务端下发的默认歌单（收听历史不足时的兜底内容）。
  final bool isFallback;

  String get dateKey => dailyRecommendationDateKey(generatedAt);

  List<String> get trackKeys => [for (final track in tracks) track.key];

  /// 播放队列的来源标识：日期 + 曲目指纹。
  ///
  /// 界面据此判断当前播放队列是否仍来自这一份推荐；跨天或同日重新生成后，
  /// 旧队列的标识会与展示中的推荐不同，不会继续被当成“正在播放”。
  String get playbackSourceId => 'rem:$dateKey:${trackKeys.join('|')}';

  Map<String, dynamic> toJson() {
    return {
      'generatedAt': generatedAt.toIso8601String(),
      'tracks': [for (final track in tracks) track.toJson()],
    };
  }

  static DailyRecommendation? fromJson(Object? raw) {
    if (raw is! Map) {
      return null;
    }
    final generatedAt = DateTime.tryParse(raw['generatedAt'] as String? ?? '');
    if (generatedAt == null) {
      return null;
    }

    final rawTracks = raw['tracks'];
    if (rawTracks is! List) {
      return null;
    }
    final tracks = <RecommendedTrack>[];
    for (final item in rawTracks) {
      final track = RecommendedTrack.fromJson(item);
      if (track != null) {
        tracks.add(track);
      }
    }

    return DailyRecommendation(generatedAt: generatedAt, tracks: tracks);
  }
}
