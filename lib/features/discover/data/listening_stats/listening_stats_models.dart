import '../../../search/data/search_models.dart';
import '../../../search/data/search_platform.dart';

/// 单个时段（按 3 小时切分）的累计收听时长。
class ListeningTimeBucket {
  const ListeningTimeBucket({required this.startHour, required this.duration});

  /// 时段起始小时，取值 0–21。
  final int startHour;

  /// 该时段内的累计收听时长。
  final Duration duration;

  String get label => '$startHour时';
}

/// 一周中某一天的收听时长。
class WeeklyListeningDay {
  const WeeklyListeningDay({required this.label, required this.duration});

  final String label;
  final Duration duration;
}

/// 当天收听时长最长的曲目。
class ListeningTopTrack {
  const ListeningTopTrack({
    required this.platform,
    required this.song,
    required this.listened,
    required this.playCount,
  });

  final SearchPlatform platform;
  final SearchSong song;

  /// 当天累计收听的时长。
  final Duration listened;

  /// 当天的播放次数。
  final int playCount;
}

/// 首页「听歌数据」卡片与统计页共用的真实收听聚合。
class ListeningStatsSnapshot {
  const ListeningStatsSnapshot({
    required this.generatedAt,
    required this.todayDuration,
    required this.todayPlays,
    required this.todayNewSongs,
    required this.todayTopTrack,
    required this.hourlyMinutes,
    required this.week,
    required this.monthlySongCounts,
  });

  /// 没有任何播放记录时的空快照。
  factory ListeningStatsSnapshot.empty(DateTime now) {
    return ListeningStatsSnapshot(
      generatedAt: now,
      todayDuration: Duration.zero,
      todayPlays: 0,
      todayNewSongs: 0,
      todayTopTrack: null,
      hourlyMinutes: List<int>.filled(24, 0),
      week: [
        for (var index = 0; index < weekdayLabels.length; index++)
          WeeklyListeningDay(
            label: weekdayLabels[index],
            duration: Duration.zero,
          ),
      ],
      monthlySongCounts: List<int>.filled(12, 0),
    );
  }

  /// 聚合时的本地时间。
  final DateTime generatedAt;

  /// 当日累计收听时长。
  final Duration todayDuration;

  /// 当日播放次数。
  final int todayPlays;

  /// 当日首次收听的歌曲数。
  final int todayNewSongs;

  /// 当日累计收听时长最长的曲目。
  final ListeningTopTrack? todayTopTrack;

  /// 按小时切分的当日收听分钟数，下标为小时。
  final List<int> hourlyMinutes;

  /// 本周周一到周日的收听时长。
  final List<WeeklyListeningDay> week;

  /// 本年各月听过的不同歌曲数，下标 0 为 1 月。
  final List<int> monthlySongCounts;

  int get todayMinutes => todayDuration.inMinutes;

  /// 按 3 小时聚合的当日时段，用于卡片与「最活跃时段」。
  List<ListeningTimeBucket> get todayTimeBuckets {
    return [
      for (var start = 0; start < 24; start += 3)
        ListeningTimeBucket(
          startHour: start,
          duration: Duration(minutes: _sumMinutes(start, start + 3)),
        ),
    ];
  }

  /// 当日收听时长最长的 3 小时时段；没有记录时为 null。
  ListeningTimeBucket? get peakTimeBucket {
    final buckets = todayTimeBuckets;
    var peak = buckets.first;
    for (final bucket in buckets.skip(1)) {
      if (bucket.duration > peak.duration) {
        peak = bucket;
      }
    }
    return peak.duration > Duration.zero ? peak : null;
  }

  int get weekTotalMinutes =>
      week.fold(0, (total, day) => total + day.duration.inMinutes);

  /// 按本周已经过去的天数计算日均，避免周一被后面几天拉低。
  int get weekAverageMinutes {
    final elapsedDays = generatedAt.weekday.clamp(1, 7);
    return (weekTotalMinutes / elapsedDays).round();
  }

  int _sumMinutes(int from, int to) {
    var total = 0;
    for (var hour = from; hour < to && hour < hourlyMinutes.length; hour++) {
      total += hourlyMinutes[hour];
    }
    return total;
  }
}

const weekdayLabels = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];
