import 'dart:math' as math;

import '../../../history/data/listening_history_entry.dart';

/// 由收听历史聚合出的口味画像。
///
/// 歌手 / 专辑权重均归一化到 0–1，便于和推荐分数直接线性组合。
/// 收藏与歌单只作为历史候选的加权信号，不会把没听过的歌带进候选池。
class ListeningTasteProfile {
  const ListeningTasteProfile({
    this.artistWeights = const {},
    this.albumWeights = const {},
    this.favoriteKeys = const {},
    this.playlistKeys = const {},
    this.totalPlays = 0,
    this.trackCount = 0,
  });

  final Map<String, double> artistWeights;
  final Map<String, double> albumWeights;

  /// 收藏与歌单中的歌曲键（`platform:songId`）。
  final Set<String> favoriteKeys;
  final Set<String> playlistKeys;

  final int totalPlays;
  final int trackCount;

  /// 一首歌可能由多位歌手合作，取其中匹配到的最高权重。
  double artistWeight(String artist) {
    var weight = 0.0;
    for (final name in splitArtistNames(artist)) {
      final current = artistWeights[name] ?? 0;
      if (current > weight) {
        weight = current;
      }
    }
    return weight;
  }

  double albumWeight(String album) {
    final key = normalizeAlbum(album);
    if (key.isEmpty) {
      return 0;
    }
    return albumWeights[key] ?? 0;
  }

  bool isFavorite(String songKey) => favoriteKeys.contains(songKey);

  bool isInPlaylist(String songKey) => playlistKeys.contains(songKey);
}

/// 把 `A / B`、`A、B` 形式的合作歌手拆成独立名字。
Iterable<String> splitArtistNames(String artist) sync* {
  for (final part in artist.split(RegExp(r'\s*/\s*|\s*、\s*'))) {
    final name = part.trim().toLowerCase();
    if (name.isNotEmpty) {
      yield name;
    }
  }
}

String normalizeAlbum(String album) => album.trim().toLowerCase();

/// 从收听历史 + 收藏 + 歌单构建画像。
ListeningTasteProfile buildListeningTasteProfile({
  required List<ListeningHistoryEntry> entries,
  Set<String> favoriteKeys = const {},
  Set<String> playlistKeys = const {},
}) {
  final artistRaw = <String, double>{};
  final albumRaw = <String, double>{};
  var totalPlays = 0;

  for (final entry in entries) {
    final playsWeight = math.log(1 + entry.playCount);
    final quality = 0.5 + 0.5 * entry.completionRate;
    final weight = playsWeight * quality;
    totalPlays += entry.playCount;

    for (final name in splitArtistNames(entry.song.artist)) {
      artistRaw[name] = (artistRaw[name] ?? 0) + weight;
    }

    final album = normalizeAlbum(entry.song.album);
    if (album.isNotEmpty) {
      albumRaw[album] = (albumRaw[album] ?? 0) + weight;
    }
  }

  return ListeningTasteProfile(
    artistWeights: _normalize(artistRaw),
    albumWeights: _normalize(albumRaw),
    favoriteKeys: favoriteKeys,
    playlistKeys: playlistKeys,
    totalPlays: totalPlays,
    trackCount: entries.length,
  );
}

Map<String, double> _normalize(Map<String, double> raw) {
  if (raw.isEmpty) {
    return <String, double>{};
  }
  final maxWeight = raw.values.reduce(math.max);
  if (maxWeight <= 0) {
    return {for (final key in raw.keys) key: 0};
  }
  return {for (final entry in raw.entries) entry.key: entry.value / maxWeight};
}
