import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/logging/app_logger.dart';
import '../search/data/search_platform.dart';
import 'data/library_codec.dart';
import 'data/playlist_cover_storage.dart';
import 'data/playlists_repository.dart';
import 'library_models.dart';

class PlaylistsState {
  const PlaylistsState({this.playlists = const [], this.loaded = false});

  /// 新建的歌单在前。
  final List<LibraryPlaylist> playlists;

  /// 是否已完成首次本地读取。
  final bool loaded;

  LibraryPlaylist? byId(String id) {
    for (final playlist in playlists) {
      if (playlist.id == id) {
        return playlist;
      }
    }
    return null;
  }

  PlaylistsState copyWith({List<LibraryPlaylist>? playlists, bool? loaded}) {
    return PlaylistsState(
      playlists: playlists ?? this.playlists,
      loaded: loaded ?? this.loaded,
    );
  }
}

/// 歌单：负责本地加载、新建/重命名/删除与歌曲成员维护。
class PlaylistsController extends Notifier<PlaylistsState> {
  /// 首次加载完成前，所有写入都排队等待，避免空状态覆盖数据库中的旧歌单。
  final _ready = Completer<void>();

  @override
  PlaylistsState build() {
    unawaited(_restore());
    return const PlaylistsState();
  }

  Future<void> _restore() async {
    // 让 build 先完成初始化；否则仓库同步抛错时会在 build 期间读取 state。
    await Future<void>.delayed(Duration.zero);
    try {
      final restored = await ref.read(playlistsRepositoryProvider).load();
      state = PlaylistsState(playlists: restored, loaded: true);
    } catch (error, stackTrace) {
      appLogger.e('读取歌单失败', error: error, stackTrace: stackTrace);
      state = state.copyWith(loaded: true);
    } finally {
      if (!_ready.isCompleted) {
        _ready.complete();
      }
    }
  }

  /// 新建歌单并一次性写入歌曲与封面，避免先出现空歌单。
  ///
  /// 歌单名称允许重复，唯一标识始终由系统生成的 [LibraryPlaylist.id] 承担；
  /// 在线歌单与系统歌单只额外记录来源，平台 ID 不会复用为本地 ID。
  Future<LibraryPlaylist?> createWithSongs(
    String title,
    List<LibrarySong> songs, {
    String description = '',
    String? coverPath,
    PlaylistSource source = PlaylistSource.local,
    SearchPlatform? sourcePlatform,
    String? sourcePlaylistId,
  }) async {
    await _ready.future;
    final trimmed = title.trim();
    if (trimmed.isEmpty) {
      return null;
    }

    final playlist = LibraryPlaylist(
      id: _nextId(),
      title: trimmed,
      description: description.trim(),
      createdAt: DateTime.now(),
      songs: _dedupeSongs(songs),
      coverPath: coverPath,
      source: source,
      sourcePlatform: sourcePlatform,
      sourcePlaylistId: sourcePlaylistId,
    );
    state = state.copyWith(
      playlists: [playlist, ...state.playlists],
      loaded: true,
    );
    await _write((repository) => repository.create(playlist));
    return playlist;
  }

  Future<void> rename(String id, String title) async {
    await _ready.future;
    final trimmed = title.trim();
    final playlist = state.byId(id);
    if (trimmed.isEmpty || playlist == null || playlist.title == trimmed) {
      return;
    }

    _replace(playlist.copyWith(title: trimmed));
    await _write((repository) => repository.updateTitle(id, trimmed));
  }

  /// 更新歌单标题、描述与封面；封面被替换后清理旧文件。
  Future<bool> updateMeta(
    String id, {
    required String title,
    required String description,
    String? coverPath,
  }) async {
    await _ready.future;
    final trimmed = title.trim();
    final trimmedDescription = description.trim();
    final playlist = state.byId(id);
    if (playlist == null || trimmed.isEmpty) {
      return false;
    }

    final nextCoverPath = coverPath ?? playlist.coverPath;
    if (playlist.title == trimmed &&
        playlist.description == trimmedDescription &&
        playlist.coverPath == nextCoverPath) {
      return true;
    }

    _replace(
      playlist.copyWith(
        title: trimmed,
        description: trimmedDescription,
        coverPath: nextCoverPath,
      ),
    );
    await _write(
      (repository) => repository.updateMeta(
        id: id,
        title: trimmed,
        description: trimmedDescription,
        coverPath: nextCoverPath,
      ),
    );
    if (playlist.coverPath != null && playlist.coverPath != nextCoverPath) {
      await deletePlaylistCover(playlist.coverPath);
    }
    return true;
  }

  Future<void> remove(String id) async {
    await _ready.future;
    final playlist = state.byId(id);
    if (playlist == null) {
      return;
    }

    state = state.copyWith(
      playlists: [
        for (final item in state.playlists)
          if (item.id != id) item,
      ],
      loaded: true,
    );
    await _write((repository) => repository.remove(id));
    await deletePlaylistCover(playlist.coverPath);
  }

  /// 把歌曲追加到歌单末尾；已存在时返回 false。
  Future<bool> addSong(String playlistId, LibrarySong song) async {
    await _ready.future;
    final playlist = state.byId(playlistId);
    if (playlist == null) {
      return false;
    }

    final key = librarySongKey(song);
    if (playlist.songs.any((item) => librarySongKey(item) == key)) {
      return false;
    }

    final updated = playlist.copyWith(songs: [...playlist.songs, song]);
    _replace(updated);
    await _write((repository) => repository.appendSongs(playlistId, [song]));
    return true;
  }

  /// 批量追加歌曲，自动跳过歌单中已存在的项；返回实际添加的数量。
  Future<int> addSongs(String playlistId, List<LibrarySong> songs) async {
    await _ready.future;
    final playlist = state.byId(playlistId);
    if (playlist == null || songs.isEmpty) {
      return 0;
    }

    final keys = {for (final song in playlist.songs) librarySongKey(song)};
    final additions = <LibrarySong>[
      for (final song in songs)
        if (keys.add(librarySongKey(song))) song,
    ];
    if (additions.isEmpty) {
      return 0;
    }

    final updated = playlist.copyWith(songs: [...playlist.songs, ...additions]);
    _replace(updated);
    await _write((repository) => repository.appendSongs(playlistId, additions));
    return additions.length;
  }

  Future<void> removeSong(String playlistId, String songKey) async {
    await _ready.future;
    final playlist = state.byId(playlistId);
    if (playlist == null) {
      return;
    }
    final index = playlist.songs.indexWhere(
      (song) => librarySongKey(song) == songKey,
    );
    if (index < 0) {
      return;
    }

    final removed = playlist.songs[index];
    final updated = playlist.copyWith(
      songs: [
        for (final song in playlist.songs)
          if (librarySongKey(song) != songKey) song,
      ],
    );
    _replace(updated);
    await _write((repository) => repository.removeSong(playlistId, removed));
  }

  /// [newIndex] 已由 ReorderableListView.onReorderItem 修正，无需再减 1。
  void reorderSongs(String playlistId, int oldIndex, int newIndex) {
    unawaited(_reorderAfterReady(playlistId, oldIndex, newIndex));
  }

  Future<void> _reorderAfterReady(
    String playlistId,
    int oldIndex,
    int newIndex,
  ) async {
    await _ready.future;
    final playlist = state.byId(playlistId);
    if (playlist == null || oldIndex < 0 || oldIndex >= playlist.songs.length) {
      return;
    }

    final target = newIndex.clamp(0, playlist.songs.length - 1);
    if (target == oldIndex) {
      return;
    }

    final songs = [...playlist.songs];
    final song = songs.removeAt(oldIndex);
    songs.insert(target, song);
    _replace(playlist.copyWith(songs: songs));
    unawaited(
      _write((repository) => repository.replaceSongs(playlistId, songs)),
    );
  }

  List<LibrarySong> _dedupeSongs(List<LibrarySong> songs) {
    final keys = <String>{};
    final result = <LibrarySong>[];
    for (final song in songs) {
      if (keys.add(librarySongKey(song))) {
        result.add(song);
      }
    }
    return result;
  }

  void _replace(LibraryPlaylist updated) {
    state = state.copyWith(
      playlists: [
        for (final playlist in state.playlists)
          if (playlist.id == updated.id) updated else playlist,
      ],
      loaded: true,
    );
  }

  /// 系统生成的歌单 ID，与名称、平台 ID 无关；同一进程内保证不重复。
  String _nextId() {
    var id = DateTime.now().microsecondsSinceEpoch;
    while (state.playlists.any((playlist) => playlist.id == '$id')) {
      id += 1;
    }
    return '$id';
  }

  Future<void> _write(
    Future<void> Function(PlaylistsRepository repository) action,
  ) async {
    try {
      await action(ref.read(playlistsRepositoryProvider));
    } catch (error, stackTrace) {
      appLogger.e('保存歌单失败', error: error, stackTrace: stackTrace);
    }
  }
}

final playlistsControllerProvider =
    NotifierProvider<PlaylistsController, PlaylistsState>(
      PlaylistsController.new,
    );
