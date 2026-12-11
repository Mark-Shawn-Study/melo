import '../lyrics_models.dart';

/// 一段可以显示间奏点的长间奏区间。
///
/// 三家平台的逐字歌词都只提供行/词时间与文本，没有对唱、背景人声、注音
/// 等字段，但行与行之间的空隙完全可以从时间轴推导出来，因此间奏点是
/// 目前唯一可以跨平台对齐 applemusic-like-lyrics 的数据相关效果。
class LyricInterlude {
  const LyricInterlude({
    required this.start,
    required this.end,
    required this.anchorIndex,
  });

  /// 间奏开始时间：上一行自然结束的时刻。
  final Duration start;

  /// 间奏结束时间：下一行开始被激活的时刻。
  final Duration end;

  /// 间奏点挂在第几行之后；-1 表示首行之前的前奏。
  final int anchorIndex;

  Duration get duration => end - start;

  bool contains(Duration position) => position >= start && position < end;
}

/// 一行的自然结束时间：最后一个词的结束时间。
///
/// 归一化会把 [LyricLine.end] 拉到下一行起点，这里必须用最后一个词的结束
/// 时间，否则行与行之间的空隙会被抹平，间奏永远无法出现。
Duration lyricNaturalEnd(LyricLine line) {
  final words = line.words;
  if (words != null && words.isNotEmpty) {
    return words.last.end;
  }
  return line.end;
}

/// 计算全部间奏区间。
///
/// [activationStarts] 是每行开始高亮的时刻；间奏在下一行开始高亮时结束，
/// 与行切换保持同一时刻。是否算作间奏由原始空隙长度决定，阈值对齐
/// applemusic-like-lyrics 的 7 秒。
List<LyricInterlude> computeLyricInterludes({
  required List<LyricLine> lines,
  required List<Duration> activationStarts,
  Duration minGap = const Duration(seconds: 7),
}) {
  final result = <LyricInterlude>[];
  if (lines.isEmpty) {
    return result;
  }

  // 首行之前的前奏。
  final firstStart = lines.first.start;
  if (firstStart >= minGap) {
    final activation = activationStarts.isNotEmpty
        ? activationStarts.first
        : firstStart;
    if (activation > Duration.zero) {
      result.add(
        LyricInterlude(start: Duration.zero, end: activation, anchorIndex: -1),
      );
    }
  }

  for (var index = 0; index + 1 < lines.length; index++) {
    final start = lyricNaturalEnd(lines[index]);
    final nextStart = lines[index + 1].start;
    if (nextStart - start < minGap) {
      continue;
    }
    final end = index + 1 < activationStarts.length
        ? activationStarts[index + 1]
        : nextStart;
    if (end <= start) {
      continue;
    }
    result.add(LyricInterlude(start: start, end: end, anchorIndex: index));
  }
  return result;
}

/// 查找某个播放位置所处的间奏；不在任何间奏内时返回 null。
LyricInterlude? interludeAt(
  List<LyricInterlude> interludes,
  Duration position,
) {
  var low = 0;
  var high = interludes.length - 1;
  while (low <= high) {
    final middle = (low + high) >> 1;
    final interlude = interludes[middle];
    if (position < interlude.start) {
      high = middle - 1;
    } else if (position >= interlude.end) {
      low = middle + 1;
    } else {
      return interlude;
    }
  }
  return null;
}
