import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/logging/app_logger.dart';
import '../search/data/search_platform.dart';
import 'data/favorites_repository.dart';
import 'data/library_codec.dart';
import 'library_models.dart';

class FavoritesState {
  const FavoritesState({this.songs = const [], this.loaded = false});

  /// 新收藏在前。
  final List<LibrarySong> songs;

  /// 是否已完成首次本地读取。
  final bool loaded;

  bool contains(SearchPlatform platform, String songId) =>
      songs.any((item) => item.platform == platform && item.song.id == songId);

  FavoritesState copyWith({List<LibrarySong>? songs, bool? loaded}) {
    return FavoritesState(
      songs: songs ?? this.songs,
      loaded: loaded ?? this.loaded,
    );
  }
}

/// 收藏：负责本地加载、收藏切换与持久化。
class FavoritesController extends Notifier<FavoritesState> {
  /// 首次加载完成前，所有写入都排队等待，避免空状态覆盖数据库中的旧收藏。
  final _ready = Completer<void>();

  @override
  FavoritesState build() {
    unawaited(_restore());
    return const FavoritesState();
  }

  Future<void> _restore() async {
    // 让 build 先完成初始化；否则仓库同步抛错时会在 build 期间读取 state。
    await Future<void>.delayed(Duration.zero);
    try {
      final restored = await ref.read(favoritesRepositoryProvider).load();
      state = FavoritesState(songs: restored, loaded: true);
    } catch (error, stackTrace) {
      appLogger.e('读取收藏失败', error: error, stackTrace: stackTrace);
      state = state.copyWith(loaded: true);
    } finally {
      if (!_ready.isCompleted) {
        _ready.complete();
      }
    }
  }

  /// 已收藏则移除，否则插入到最前。
  Future<void> toggle(LibrarySong song) async {
    await _ready.future;
    final key = librarySongKey(song);
    final exists = state.songs.any((item) => librarySongKey(item) == key);

    state = state.copyWith(
      songs: exists
          ? [
              for (final item in state.songs)
                if (librarySongKey(item) != key) item,
            ]
          : [song, ...state.songs],
      loaded: true,
    );

    try {
      final repository = ref.read(favoritesRepositoryProvider);
      if (exists) {
        await repository.remove(song);
      } else {
        await repository.add(song);
      }
    } catch (error, stackTrace) {
      appLogger.e('保存收藏失败', error: error, stackTrace: stackTrace);
    }
  }

  Future<void> remove(LibrarySong song) async {
    await _ready.future;
    final key = librarySongKey(song);
    if (!state.songs.any((item) => librarySongKey(item) == key)) {
      return;
    }

    state = state.copyWith(
      songs: [
        for (final item in state.songs)
          if (librarySongKey(item) != key) item,
      ],
      loaded: true,
    );

    try {
      await ref.read(favoritesRepositoryProvider).remove(song);
    } catch (error, stackTrace) {
      appLogger.e('保存收藏失败', error: error, stackTrace: stackTrace);
    }
  }
}

final favoritesControllerProvider =
    NotifierProvider<FavoritesController, FavoritesState>(
      FavoritesController.new,
    );
