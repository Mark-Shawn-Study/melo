import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/logging/app_logger.dart';
import '../search/data/search_models.dart';
import '../search/data/search_platform.dart';
import 'data/listening_history_entry.dart';
import 'data/listening_history_repository.dart';

class ListeningHistoryState {
  const ListeningHistoryState({this.entries = const [], this.loaded = false});

  /// 按播放时间倒序排列，最新的在前。
  final List<ListeningHistoryEntry> entries;

  /// 是否已完成首次本地读取。
  final bool loaded;

  ListeningHistoryState copyWith({
    List<ListeningHistoryEntry>? entries,
    bool? loaded,
  }) {
    return ListeningHistoryState(
      entries: entries ?? this.entries,
      loaded: loaded ?? this.loaded,
    );
  }
}

/// 收听历史：负责本地加载、去重记录与持久化。
///
/// 同一平台同一首歌只保留一条聚合记录，再次播放时移到最前并累加播放次数；
/// 逐次播放行为写入数据库的 play_events，供后续推荐分析使用。
class ListeningHistoryController extends Notifier<ListeningHistoryState> {
  static const _maxEntries = ListeningHistoryRepository.maxEntries;

  /// 首次加载完成前，所有写入都排队等待，避免空状态覆盖数据库中的旧记录。
  final _ready = Completer<void>();

  @override
  ListeningHistoryState build() {
    unawaited(_restore());
    return const ListeningHistoryState();
  }

  Future<void> _restore() async {
    // 让 build 先完成初始化；否则仓库同步抛错时会在 build 期间读取 state。
    await Future<void>.delayed(Duration.zero);
    final stopwatch = Stopwatch()..start();
    try {
      final repository = ref.read(listeningHistoryRepositoryProvider);
      final restored = await repository.load();

      state = ListeningHistoryState(
        entries: restored.take(_maxEntries).toList(),
        loaded: true,
      );
      stopwatch.stop();
      appLogger.i(
        '收听历史加载：${restored.length} 首，'
        '耗时 ${stopwatch.elapsedMilliseconds}ms',
      );

      // 后台清理过期历史与播放事件，不阻塞首屏。
      unawaited(repository.prune());
    } catch (error, stackTrace) {
      appLogger.e('读取收听历史失败', error: error, stackTrace: stackTrace);
      state = state.copyWith(loaded: true);
    } finally {
      if (!_ready.isCompleted) {
        _ready.complete();
      }
    }
  }

  /// 移除一条收听记录；不存在时忽略。
  Future<void> remove(ListeningHistoryEntry entry) async {
    await _ready.future;
    final key = entry.key;
    if (!state.entries.any((item) => item.key == key)) {
      return;
    }

    state = state.copyWith(
      entries: [
        for (final item in state.entries)
          if (item.key != key) item,
      ],
      loaded: true,
    );

    try {
      await ref
          .read(listeningHistoryRepositoryProvider)
          .remove(platform: entry.platform, songId: entry.song.id);
      _bumpDataRevision();
    } catch (error, stackTrace) {
      appLogger.e('删除收听记录失败', error: error, stackTrace: stackTrace);
    }
  }

  Future<void> record({
    required SearchPlatform platform,
    required SearchSong song,
  }) async {
    await _ready.future;
    final now = DateTime.now();
    final entries = <ListeningHistoryEntry>[];
    ListeningHistoryEntry? played;

    for (final entry in state.entries) {
      if (entry.platform == platform && entry.song.id == song.id) {
        played = entry.copyWith(
          song: song,
          playedAt: now,
          playCount: entry.playCount + 1,
        );
      } else {
        entries.add(entry);
      }
    }

    final saved =
        played ??
        ListeningHistoryEntry(
          platform: platform,
          song: song,
          playedAt: now,
          firstPlayedAt: now,
        );
    entries.insert(0, saved);
    if (entries.length > _maxEntries) {
      entries.removeRange(_maxEntries, entries.length);
    }

    state = ListeningHistoryState(entries: entries, loaded: true);

    try {
      await ref.read(listeningHistoryRepositoryProvider).upsert(saved);
      _bumpDataRevision();
    } catch (error, stackTrace) {
      appLogger.e('保存收听历史失败', error: error, stackTrace: stackTrace);
    }
  }

  /// 记录一次播放结束后的行为：实际收听时长、是否听完、是否提前切走。
  ///
  /// 由播放器在切歌 / 自然播完时调用，不改变播放次数与最近播放时间；
  /// 同时在 play_events 中追加一条逐次播放事件。
  Future<void> recordListening({
    required SearchPlatform platform,
    required String songId,
    required DateTime startedAt,
    required Duration listened,
    required bool completed,
    required bool skipped,
    required String source,
  }) async {
    await _ready.future;
    final key = '${platform.name}:$songId';
    final index = state.entries.indexWhere((entry) => entry.key == key);
    if (index < 0) {
      return;
    }

    final entry = state.entries[index];
    final updated = entry.copyWith(
      totalListenedMs: entry.totalListenedMs + listened.inMilliseconds,
      completedPlays: entry.completedPlays + (completed ? 1 : 0),
      skippedPlays: entry.skippedPlays + (skipped ? 1 : 0),
    );
    final entries = [...state.entries];
    entries[index] = updated;

    state = state.copyWith(entries: entries, loaded: true);

    try {
      await ref
          .read(listeningHistoryRepositoryProvider)
          .recordListening(
            entry: updated,
            startedAt: startedAt,
            listened: listened,
            completed: completed,
            skipped: skipped,
            source: source,
          );
      _bumpDataRevision();
    } catch (error, stackTrace) {
      appLogger.e('保存收听行为失败', error: error, stackTrace: stackTrace);
    }
  }

  /// 通知统计类 Provider 重新聚合数据库中的真实记录。
  void _bumpDataRevision() {
    ref.read(listeningDataRevisionProvider.notifier).bump();
  }
}

final listeningHistoryControllerProvider =
    NotifierProvider<ListeningHistoryController, ListeningHistoryState>(
      ListeningHistoryController.new,
    );

/// 收听数据写入数据库后递增。
///
/// 「听歌数据」卡片与统计页监听该值，只在持久化完成后重新查询，
/// 避免读到尚未写入的播放事件。
class ListeningDataRevision extends Notifier<int> {
  @override
  int build() => 0;

  void bump() => state++;
}

final listeningDataRevisionProvider =
    NotifierProvider<ListeningDataRevision, int>(ListeningDataRevision.new);
