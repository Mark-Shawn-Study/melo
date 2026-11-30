import 'dart:math';

import '../search/data/search_models.dart';
import '../search/data/search_platform.dart';

/// 入队时的歌曲描述。
typedef QueueTrack = ({SearchPlatform platform, SearchSong song});

/// 队列中的一项。
///
/// [uid] 仅在当前队列内唯一，用于列表动画的稳定 key；
/// 同一首歌允许重复入队，因此不能用平台 + 歌曲 id 作为列表 key。
class QueueEntry {
  const QueueEntry({required this.uid, required this.track});

  final int uid;
  final QueueTrack track;

  SearchPlatform get platform => track.platform;

  SearchSong get song => track.song;

  /// 同一平台下同一首歌的标识，用于历史记录等去重场景。
  String get key => '${track.platform.name}:${track.song.id}';
}

/// 播放模式：随机 → 列表循环 → 单曲循环，点击依次切换。
enum PlayMode {
  shuffle('随机播放'),
  listLoop('列表循环'),
  singleLoop('单曲循环');

  const PlayMode(this.label);

  final String label;

  PlayMode get next => PlayMode.values[(index + 1) % PlayMode.values.length];
}

/// 计算下一首的目标索引；没有下一首时返回 null。
///
/// - 单曲循环且来自自然播放结束：返回当前索引（由调用方重播）。
/// - 列表循环：顺序前进并在末尾回到开头。
/// - 随机：从其它索引中随机选择，保证与当前不同。
/// - 队列只有一首：列表循环返回 0，随机返回 null。
int? nextQueueIndex({
  required int currentIndex,
  required int length,
  required PlayMode mode,
  required bool fromCompletion,
  required Random random,
}) {
  if (length <= 0 || currentIndex < 0 || currentIndex >= length) {
    return null;
  }
  if (mode == PlayMode.singleLoop && fromCompletion) {
    return currentIndex;
  }
  if (length == 1) {
    return mode == PlayMode.listLoop ? 0 : null;
  }
  return switch (mode) {
    PlayMode.shuffle => _randomOtherIndex(currentIndex, length, random),
    PlayMode.listLoop || PlayMode.singleLoop => (currentIndex + 1) % length,
  };
}

/// 计算上一首的目标索引；没有上一首时返回 null。
///
/// 随机模式优先回到随机历史栈中的上一首；没有历史时回退为顺序上一首。
int? previousQueueIndex({
  required int currentIndex,
  required int length,
  required PlayMode mode,
  int? shuffleHistoryLast,
}) {
  if (length <= 0 || currentIndex < 0 || currentIndex >= length) {
    return null;
  }
  if (mode == PlayMode.shuffle &&
      shuffleHistoryLast != null &&
      shuffleHistoryLast >= 0 &&
      shuffleHistoryLast < length) {
    return shuffleHistoryLast;
  }
  if (length == 1) {
    return 0;
  }
  return (currentIndex - 1 + length) % length;
}

/// 重排当前曲之前或之后同一区的队列项。
///
/// [newIndex] 使用 Flutter `ReorderableListView.onReorderItem` 的语义：
/// 它已经为移除旧项做过索引修正。当前曲不参与拖拽；
/// 已播放歌曲只在当前曲之前重排，待播放歌曲只在当前曲之后重排，
/// 避免当前播放索引发生漂移。
List<T> reorderQueueSection<T>({
  required List<T> items,
  required int currentIndex,
  required int oldIndex,
  required int newIndex,
}) {
  if (oldIndex < 0 || oldIndex >= items.length || oldIndex == currentIndex) {
    return items;
  }

  final isBeforeCurrent = oldIndex < currentIndex;
  final minTarget = isBeforeCurrent ? 0 : currentIndex + 1;
  final maxTarget = isBeforeCurrent ? currentIndex - 1 : items.length - 1;

  var target = newIndex;
  if (target < minTarget) {
    target = minTarget;
  }
  if (target > maxTarget) {
    target = maxTarget;
  }
  if (target == oldIndex) {
    return items;
  }

  final next = [...items];
  final item = next.removeAt(oldIndex);
  next.insert(target, item);
  return next;
}

int _randomOtherIndex(int currentIndex, int length, Random random) {
  final offset = random.nextInt(length - 1);
  return offset < currentIndex ? offset : offset + 1;
}
