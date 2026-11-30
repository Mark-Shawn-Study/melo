import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../shared/widgets/circle_icon_button.dart';
import '../../shared/widgets/page_header.dart';
import '../../shared/widgets/placeholder_view.dart';
import '../history/listening_history_controller.dart';
import 'data/library_codec.dart';
import 'favorites_controller.dart';
import 'library_models.dart';
import 'playlists_controller.dart';
import 'widgets/entrance_reveal.dart';
import 'widgets/library_items.dart';
import 'widgets/selectable_song_row.dart';

/// 「我的收藏」在来源列表中的固定 id。
const addSongsFavoritesSourceId = 'favorites';

enum _AddSongsTab { history, playlists }

/// 添加歌曲：从历史播放或我的歌单中挑选歌曲加入目标歌单。
class AddSongsPage extends ConsumerStatefulWidget {
  const AddSongsPage({super.key, required this.playlistId});

  final String playlistId;

  @override
  ConsumerState<AddSongsPage> createState() => _AddSongsPageState();
}

class _AddSongsPageState extends ConsumerState<AddSongsPage> {
  final Map<String, LibrarySong> _selected = {};

  _AddSongsTab _tab = _AddSongsTab.history;
  bool _adding = false;

  /// 列表项错峰入场的窗口：页面打开 850ms 后关闭，滚动时不再逐项重播。
  bool _entranceActive = true;
  Timer? _entranceTimer;

  @override
  void initState() {
    super.initState();
    _startEntranceWindow();
  }

  @override
  void dispose() {
    _entranceTimer?.cancel();
    super.dispose();
  }

  void _startEntranceWindow() {
    _entranceTimer?.cancel();
    _entranceTimer = Timer(const Duration(milliseconds: 850), () {
      if (mounted) {
        setState(() => _entranceActive = false);
      }
    });
  }

  void _selectTab(int index) {
    final next = _AddSongsTab.values[index];
    if (next == _tab) {
      return;
    }
    setState(() {
      _tab = next;
      _entranceActive = true;
    });
    _startEntranceWindow();
  }

  void _toggle(LibrarySong song) {
    final key = librarySongKey(song);
    setState(() {
      if (_selected.containsKey(key)) {
        _selected.remove(key);
      } else {
        _selected[key] = song;
      }
    });
  }

  Future<void> _addSelected() async {
    if (_selected.isEmpty || _adding) {
      return;
    }

    setState(() => _adding = true);
    final selected = _selected.values.toList();
    final added = await ref
        .read(playlistsControllerProvider.notifier)
        .addSongs(widget.playlistId, selected);
    if (!mounted) {
      return;
    }
    _showAddResult(context, added: added, total: selected.length);
    context.pop();
  }

  Future<void> _openSource(String sourceId) async {
    final added = await context.push<bool>(
      '/playlists/${widget.playlistId}/add/source/$sourceId',
    );
    if (added == true && mounted) {
      context.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final playlist = ref.watch(
      playlistsControllerProvider.select(
        (state) => state.byId(widget.playlistId),
      ),
    );

    if (playlist == null) {
      return _MissingPlaylistPage(onBack: () => context.pop());
    }

    final favorites = ref.watch(
      favoritesControllerProvider.select((state) => state.songs),
    );
    final playlists = ref.watch(
      playlistsControllerProvider.select((state) => state.playlists),
    );
    final history = ref.watch(listeningHistoryControllerProvider);

    final targetKeys = {
      for (final song in playlist.songs) librarySongKey(song),
    };
    final historySongs = <LibrarySong>[];
    final seen = <String>{};
    for (final entry in history.entries) {
      final song = (platform: entry.platform, song: entry.song);
      final key = librarySongKey(song);
      if (targetKeys.contains(key) || !seen.add(key)) {
        continue;
      }
      historySongs.add(song);
    }
    final sourcePlaylists = [
      for (final item in playlists)
        if (item.id != playlist.id) item,
    ];

    return Scaffold(
      backgroundColor: scheme.surface,
      body: SafeArea(
        child: Column(
          children: [
            PageHeader(
              title: '添加歌曲',
              horizontalPadding: 20,
              leading: CircleIconButton(
                icon: Icons.arrow_back_rounded,
                tooltip: '返回',
                onPressed: () => context.pop(),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: _SourceTabs(
                labels: const ['历史播放', '我的歌单'],
                selectedIndex: _tab.index,
                onSelected: _selectTab,
              ),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned.fill(
                    child: _tab == _AddSongsTab.history
                        ? _buildHistory(historySongs)
                        : _buildPlaylists(favorites, sourcePlaylists),
                  ),
                  if (_tab == _AddSongsTab.history)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: _AddActionBar(
                        count: _selected.length,
                        enabled: _selected.isNotEmpty && !_adding,
                        onPressed: _addSelected,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHistory(List<LibrarySong> songs) {
    if (songs.isEmpty) {
      return const PlaceholderView(
        icon: Icons.history_rounded,
        title: '暂无可添加的歌曲',
        description: '最近播放的歌曲会出现在这里；已在歌单中的歌曲不会重复显示。',
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.only(top: 2, bottom: 96),
      itemCount: songs.length,
      itemBuilder: (context, index) {
        final song = songs[index];
        final key = librarySongKey(song);
        return EntranceReveal(
          key: ValueKey(key),
          order: index,
          play: _entranceActive,
          child: SelectableSongRow(
            song: song,
            selected: _selected.containsKey(key),
            onTap: () => _toggle(song),
          ),
        );
      },
    );
  }

  Widget _buildPlaylists(
    List<LibrarySong> favorites,
    List<LibraryPlaylist> playlists,
  ) {
    final theme = Theme.of(context);

    return ListView(
      padding: const EdgeInsets.only(top: 2, bottom: 24),
      children: [
        EntranceReveal(
          order: 0,
          play: _entranceActive,
          child: _SourceRow(
            title: '我的收藏',
            count: favorites.length,
            icon: Icons.favorite_rounded,
            coverUrl: favorites.isEmpty ? null : favorites.first.song.coverUrl,
            onTap: () => _openSource(addSongsFavoritesSourceId),
          ),
        ),
        for (var index = 0; index < playlists.length; index++)
          EntranceReveal(
            key: ValueKey(playlists[index].id),
            order: index + 1,
            play: _entranceActive,
            child: _SourceRow(
              title: playlists[index].title,
              count: playlists[index].songCount,
              icon: Icons.queue_music_rounded,
              coverUrl: playlists[index].coverUrl,
              coverPath: playlists[index].coverPath,
              onTap: () => _openSource(playlists[index].id),
            ),
          ),
        if (playlists.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
            child: Text(
              '还没有自建歌单',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
      ],
    );
  }
}

/// 二级页面：加载某个来源（我的收藏 / 自建歌单）的歌曲供选择。
class AddSongsSourcePage extends ConsumerStatefulWidget {
  const AddSongsSourcePage({
    super.key,
    required this.playlistId,
    required this.sourceId,
  });

  final String playlistId;
  final String sourceId;

  @override
  ConsumerState<AddSongsSourcePage> createState() => _AddSongsSourcePageState();
}

class _AddSongsSourcePageState extends ConsumerState<AddSongsSourcePage> {
  final Map<String, LibrarySong> _selected = {};

  bool _adding = false;
  bool _entranceActive = true;
  Timer? _entranceTimer;

  @override
  void initState() {
    super.initState();
    _entranceTimer = Timer(const Duration(milliseconds: 850), () {
      if (mounted) {
        setState(() => _entranceActive = false);
      }
    });
  }

  @override
  void dispose() {
    _entranceTimer?.cancel();
    super.dispose();
  }

  bool get _isFavorites => widget.sourceId == addSongsFavoritesSourceId;

  void _toggle(LibrarySong song) {
    final key = librarySongKey(song);
    setState(() {
      if (_selected.containsKey(key)) {
        _selected.remove(key);
      } else {
        _selected[key] = song;
      }
    });
  }

  Future<void> _addSelected() async {
    if (_selected.isEmpty || _adding) {
      return;
    }

    setState(() => _adding = true);
    final selected = _selected.values.toList();
    final added = await ref
        .read(playlistsControllerProvider.notifier)
        .addSongs(widget.playlistId, selected);
    if (!mounted) {
      return;
    }
    _showAddResult(context, added: added, total: selected.length);
    context.pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final playlist = ref.watch(
      playlistsControllerProvider.select(
        (state) => state.byId(widget.playlistId),
      ),
    );
    final sourcePlaylist = _isFavorites
        ? null
        : ref.watch(
            playlistsControllerProvider.select(
              (state) => state.byId(widget.sourceId),
            ),
          );
    final favorites = ref.watch(
      favoritesControllerProvider.select((state) => state.songs),
    );

    if (playlist == null || (!_isFavorites && sourcePlaylist == null)) {
      return _MissingPlaylistPage(
        onBack: () => context.pop(),
        title: _isFavorites ? '我的收藏' : '添加歌曲',
      );
    }

    final title = _isFavorites ? '我的收藏' : sourcePlaylist!.title;
    final targetKeys = {
      for (final song in playlist.songs) librarySongKey(song),
    };
    final sourceSongs = _isFavorites ? favorites : sourcePlaylist!.songs;
    final songs = [
      for (final song in sourceSongs)
        if (!targetKeys.contains(librarySongKey(song))) song,
    ];

    return Scaffold(
      backgroundColor: scheme.surface,
      body: SafeArea(
        child: Column(
          children: [
            PageHeader(
              title: title,
              horizontalPadding: 20,
              leading: CircleIconButton(
                icon: Icons.arrow_back_rounded,
                tooltip: '返回',
                onPressed: () => context.pop(),
              ),
            ),
            Expanded(
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned.fill(
                    child: songs.isEmpty
                        ? const PlaceholderView(
                            icon: Icons.library_music_outlined,
                            title: '暂无可添加的歌曲',
                            description: '这个歌单为空，或其中的歌曲都已在当前歌单中。',
                          )
                        : ListView.builder(
                            padding: const EdgeInsets.only(top: 2, bottom: 96),
                            itemCount: songs.length,
                            itemBuilder: (context, index) {
                              final song = songs[index];
                              final key = librarySongKey(song);
                              return EntranceReveal(
                                key: ValueKey(key),
                                order: index,
                                play: _entranceActive,
                                child: SelectableSongRow(
                                  song: song,
                                  selected: _selected.containsKey(key),
                                  onTap: () => _toggle(song),
                                ),
                              );
                            },
                          ),
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: _AddActionBar(
                      count: _selected.length,
                      enabled: _selected.isNotEmpty && !_adding,
                      onPressed: _addSelected,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

void _showAddResult(
  BuildContext context, {
  required int added,
  required int total,
}) {
  final skipped = total - added;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(
        skipped > 0 ? '已添加 $added 首，$skipped 首已在歌单中' : '已添加 $added 首',
      ),
    ),
  );
}

class _MissingPlaylistPage extends StatelessWidget {
  const _MissingPlaylistPage({required this.onBack, this.title = '添加歌曲'});

  final VoidCallback onBack;
  final String title;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).colorScheme.surface,
      body: SafeArea(
        child: Column(
          children: [
            PageHeader(
              title: title,
              horizontalPadding: 20,
              leading: CircleIconButton(
                icon: Icons.arrow_back_rounded,
                tooltip: '返回',
                onPressed: onBack,
              ),
            ),
            const Expanded(
              child: PlaceholderView(
                icon: Icons.queue_music_rounded,
                title: '歌单不存在',
                description: '它可能已被删除。',
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 胶囊分段：历史播放 / 我的歌单。
class _SourceTabs extends StatelessWidget {
  const _SourceTabs({
    required this.labels,
    required this.selectedIndex,
    required this.onSelected,
  });

  final List<String> labels;
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Container(
      height: 44,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        children: [
          for (var index = 0; index < labels.length; index++)
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => onSelected(index),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeOutCubic,
                  decoration: BoxDecoration(
                    color: index == selectedIndex
                        ? scheme.primaryContainer
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Center(
                    child: AnimatedDefaultTextStyle(
                      duration: const Duration(milliseconds: 200),
                      curve: Curves.easeOutCubic,
                      style:
                          theme.textTheme.labelLarge?.copyWith(
                            fontWeight: FontWeight.w600,
                            color: index == selectedIndex
                                ? scheme.onPrimaryContainer
                                : scheme.onSurfaceVariant,
                          ) ??
                          const TextStyle(),
                      child: Text(
                        labels[index],
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// 来源歌单行：我的收藏固定为第一项，随后是自建歌单。
class _SourceRow extends StatelessWidget {
  const _SourceRow({
    required this.title,
    required this.count,
    required this.icon,
    required this.onTap,
    this.coverUrl,
    this.coverPath,
  });

  final String title;
  final int count;
  final IconData icon;
  final VoidCallback onTap;
  final String? coverUrl;
  final String? coverPath;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
          child: Row(
            children: [
              SizedBox(
                width: 48,
                height: 48,
                child: LibraryCover(
                  url: coverUrl,
                  filePath: coverPath,
                  radius: 12,
                  icon: icon,
                  neutralFallback: true,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '$count 首',
                      maxLines: 1,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                size: 20,
                color: scheme.onSurfaceVariant.withValues(alpha: 0.6),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 底部「添加 N 首」操作条，样式对齐创建歌单页。
class _AddActionBar extends StatelessWidget {
  const _AddActionBar({
    required this.count,
    required this.enabled,
    required this.onPressed,
  });

  final int count;
  final bool enabled;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final container = enabled ? scheme.primary : scheme.surfaceContainerHigh;
    final content = enabled
        ? scheme.onPrimary
        : scheme.onSurfaceVariant.withValues(alpha: 0.5);
    final label = count == 0 ? '添加' : '添加 $count 首';

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: const Cubic(0.05, 0.7, 0.1, 1),
        height: 52,
        decoration: BoxDecoration(
          color: container,
          borderRadius: BorderRadius.circular(26),
          boxShadow: [
            BoxShadow(
              color: scheme.shadow.withValues(alpha: 0.16),
              blurRadius: 18,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: enabled ? onPressed : null,
            child: Center(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 180),
                reverseDuration: const Duration(milliseconds: 120),
                transitionBuilder: (child, animation) =>
                    FadeTransition(opacity: animation, child: child),
                child: Text(
                  label,
                  key: ValueKey(label),
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: content,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
