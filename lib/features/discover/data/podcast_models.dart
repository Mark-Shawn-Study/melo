import '../../player/queue_models.dart';
import '../../search/data/search_models.dart';
import '../../search/data/search_platform.dart';

/// 服务端下发的一期每日播客。
class PodcastEpisode {
  const PodcastEpisode({
    required this.id,
    required this.title,
    required this.host,
    required this.description,
    required this.coverUrl,
    required this.audioUrl,
    required this.lyricsUrl,
    required this.duration,
    required this.publishDate,
    required this.status,
  });

  factory PodcastEpisode.fromJson(Map<String, dynamic> json) {
    final publishDate = DateTime.tryParse(
      (json['publishDate'] as String? ?? '').trim(),
    );
    final durationSeconds = (json['durationSeconds'] as num?)?.toInt() ?? 0;

    return PodcastEpisode(
      id: (json['id'] as String? ?? '').trim(),
      title: (json['title'] as String? ?? '').trim(),
      host: (json['host'] as String? ?? '').trim(),
      description: (json['description'] as String? ?? '').trim(),
      coverUrl: (json['coverUrl'] as String? ?? '').trim(),
      audioUrl: (json['audioUrl'] as String? ?? '').trim(),
      lyricsUrl: (json['lyricsUrl'] as String? ?? '').trim(),
      duration: Duration(seconds: durationSeconds > 0 ? durationSeconds : 0),
      publishDate: publishDate,
      status: (json['status'] as String? ?? '').trim(),
    );
  }

  final String id;
  final String title;
  final String host;
  final String description;
  final String coverUrl;
  final String audioUrl;
  final String lyricsUrl;
  final Duration duration;
  final DateTime? publishDate;
  final String status;

  /// 供今日播客的本地缓存写入；字段与 [PodcastEpisode.fromJson] 对应。
  Map<String, Object?> toJson() {
    return {
      'id': id,
      'title': title,
      'host': host,
      'description': description,
      'coverUrl': coverUrl,
      'audioUrl': audioUrl,
      'lyricsUrl': lyricsUrl,
      'durationSeconds': duration.inSeconds,
      'publishDate': publishDate?.toIso8601String(),
      'status': status,
    };
  }

  /// 播客在 Melo 中按歌曲处理，走同一套播放器、历史与统计。
  QueueTrack toQueueTrack() {
    return (
      platform: SearchPlatform.podcast,
      song: SearchSong(
        id: id,
        title: title,
        artist: host.isEmpty ? 'Melo Radio' : host,
        album: '每日播客',
        duration: duration,
        coverUrl: coverUrl.isEmpty ? null : coverUrl,
        extras: {
          if (audioUrl.isNotEmpty) 'audioUrl': audioUrl,
          if (lyricsUrl.isNotEmpty) 'lyricsUrl': lyricsUrl,
          'podcastId': id,
          if (publishDate != null)
            'publishDate': publishDate!.toIso8601String(),
          'cacheKey': _cacheKey,
        },
      ),
    );
  }

  String get dateLabel {
    final date = publishDate;
    if (date == null) {
      return '';
    }
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final target = DateTime(date.year, date.month, date.day);
    final delta = today.difference(target).inDays;
    if (delta == 0) {
      return '今天';
    }
    if (delta == 1) {
      return '昨天';
    }
    return '${date.month}月${date.day}日';
  }

  /// 音频地址更新后需要换一个缓存键，避免继续播放旧文件。
  String get _cacheKey {
    if (audioUrl.isEmpty) {
      return id;
    }
    return '$id-${_fingerprint(audioUrl)}';
  }

  static String _fingerprint(String value) {
    var hash = 0x811c9dc5;
    for (final code in value.codeUnits) {
      hash ^= code;
      hash = (hash * 0x01000193) & 0xffffffff;
    }
    return hash.toRadixString(16);
  }
}

/// 播客历史分页结果。
class PodcastPage {
  const PodcastPage({required this.items, this.nextBefore});

  final List<PodcastEpisode> items;
  final String? nextBefore;
}
