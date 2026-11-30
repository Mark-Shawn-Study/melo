import 'package:flutter/material.dart';

import '../search/data/search_models.dart';
import '../search/data/search_platform.dart';

/// 收藏中的一首歌：平台与统一歌曲模型，可直接交给播放器。
typedef LibrarySong = ({SearchPlatform platform, SearchSong song});

/// 歌单来源，仅用于追溯创建方式；定位歌单始终使用 [LibraryPlaylist.id]。
enum PlaylistSource {
  /// 用户在本机新建。
  local,

  /// 从在线平台歌单保存到本地。
  online,

  /// 系统生成，例如「你的 REM」。
  system,
}

/// 保存在本机的歌单：标题、描述、创建时间、歌曲成员与来源信息。
class LibraryPlaylist {
  const LibraryPlaylist({
    required this.id,
    required this.title,
    required this.createdAt,
    this.description = '',
    this.songs = const [],
    this.coverPath,
    this.source = PlaylistSource.local,
    this.sourcePlatform,
    this.sourcePlaylistId,
  });

  /// 标题与描述的字数上限；标题输入框与重命名对话框共用。
  static const int maxTitleLength = 20;
  static const int maxDescriptionLength = 200;

  /// 系统生成的唯一标识。歌单名称允许重复，定位、编辑与删除都用它。
  final String id;
  final String title;

  /// 用户填写的描述；在线歌单保存时写入平台描述，系统歌单写入默认描述。
  final String description;

  final DateTime createdAt;

  /// 添加顺序即播放顺序，可在歌单详情页拖动调整。
  final List<LibrarySong> songs;

  /// 用户选择的本地封面文件；为空时回落到首曲封面 / 主题渐变。
  final String? coverPath;

  /// 歌单来源；在线歌单保存到本地后仍会分配新的本地 [id]。
  final PlaylistSource source;

  /// 在线歌单的来源平台；本地与系统歌单为空。
  final SearchPlatform? sourcePlatform;

  /// 来源侧标识：在线歌单为平台歌单 ID，系统歌单为系统键。
  final String? sourcePlaylistId;

  int get songCount => songs.length;

  /// 「来自 xx」中的创建者：本人、平台名称或 Melo。
  String get creatorLabel => switch (source) {
    PlaylistSource.local => '我',
    PlaylistSource.online => sourcePlatform?.label ?? '在线平台',
    PlaylistSource.system => 'Melo',
  };

  /// 卡片上的来源文案：本地歌单显示「来自我」，在线/系统歌单显示对应角色。
  String get sourceLabel => '来自$creatorLabel';

  /// 无本地封面时取第一首歌的封面。
  String? get coverUrl {
    if (songs.isEmpty) {
      return null;
    }
    return songs.first.song.coverUrl;
  }

  LibraryPlaylist copyWith({
    String? title,
    String? description,
    List<LibrarySong>? songs,
    String? coverPath,
  }) {
    return LibraryPlaylist(
      id: id,
      title: title ?? this.title,
      description: description ?? this.description,
      createdAt: createdAt,
      songs: songs ?? this.songs,
      coverPath: coverPath ?? this.coverPath,
      source: source,
      sourcePlatform: sourcePlatform,
      sourcePlaylistId: sourcePlaylistId,
    );
  }
}

/// 音乐库的三个分段。
enum LibraryTab {
  favorites('收藏', '搜索收藏', '首收藏'),
  playlists('歌单', '搜索歌单', '个歌单'),
  online('在线', '搜索在线歌单', '个在线歌单');

  const LibraryTab(this.label, this.searchHint, this.countUnit);

  final String label;

  /// 搜索胶囊的占位文案。
  final String searchHint;

  /// 「找到 N …」的量词。
  final String countUnit;
}

/// 收藏排序方式。
enum SongSort {
  titleAsc('标题 A→Z', Icons.sort_by_alpha),
  titleDesc('标题 Z→A', Icons.sort_by_alpha),
  artistAsc('歌手 A→Z', Icons.person_outline),
  artistDesc('歌手 Z→A', Icons.person_outline),
  durationAsc('时长从短到长', Icons.schedule),
  durationDesc('时长从长到短', Icons.schedule);

  const SongSort(this.label, this.icon);

  final String label;
  final IconData icon;

  int compare(LibrarySong a, LibrarySong b) => switch (this) {
    SongSort.titleAsc => _text(a.song.title, b.song.title),
    SongSort.titleDesc => _text(b.song.title, a.song.title),
    SongSort.artistAsc => _text(a.song.artist, b.song.artist),
    SongSort.artistDesc => _text(b.song.artist, a.song.artist),
    SongSort.durationAsc => a.song.duration.compareTo(b.song.duration),
    SongSort.durationDesc => b.song.duration.compareTo(a.song.duration),
  };
}

/// 歌单排序方式。
enum PlaylistSort {
  titleAsc('标题 A→Z', Icons.sort_by_alpha),
  titleDesc('标题 Z→A', Icons.sort_by_alpha),
  countDesc('歌曲数从多到少', Icons.format_list_numbered),
  countAsc('歌曲数从少到多', Icons.format_list_numbered);

  const PlaylistSort(this.label, this.icon);

  final String label;
  final IconData icon;

  int compare(LibraryPlaylist a, LibraryPlaylist b) => switch (this) {
    PlaylistSort.titleAsc => _text(a.title, b.title),
    PlaylistSort.titleDesc => _text(b.title, a.title),
    PlaylistSort.countDesc => b.songCount.compareTo(a.songCount),
    PlaylistSort.countAsc => a.songCount.compareTo(b.songCount),
  };
}

int _text(String a, String b) => a.toLowerCase().compareTo(b.toLowerCase());
