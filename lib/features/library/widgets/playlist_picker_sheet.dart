import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../data/library_codec.dart';
import '../library_models.dart';
import '../playlists_controller.dart';
import 'library_items.dart';

/// 「选择歌单」弹层：点击歌单加入当前歌曲；已在歌单中的再次点击可移出。
Future<void> showPlaylistPickerSheet(
  BuildContext context, {
  required LibrarySong song,
}) {
  final pageContext = context;

  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheetContext) {
      return Consumer(
        builder: (context, ref, _) {
          final theme = Theme.of(context);
          final playlists = ref.watch(playlistsControllerProvider).playlists;
          final songKey = librarySongKey(song);

          return SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '选择歌单',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    song.song.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 12),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const _LeadingIcon(icon: Icons.add_rounded),
                    title: const Text('新建歌单'),
                    onTap: () {
                      Navigator.of(context).pop();
                      pageContext.push<void>('/playlists/new', extra: song);
                    },
                  ),
                  if (playlists.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      child: Text(
                        '还没有歌单，先创建一个吧。',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    )
                  else
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 320),
                      child: ListView.builder(
                        shrinkWrap: true,
                        itemCount: playlists.length,
                        itemBuilder: (context, index) {
                          final playlist = playlists[index];
                          final exists = playlist.songs.any(
                            (item) => librarySongKey(item) == songKey,
                          );

                          return ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: SizedBox(
                              width: 40,
                              height: 40,
                              child: LibraryCover(
                                url: playlist.coverUrl,
                                filePath: playlist.coverPath,
                                radius: 10,
                                icon: Icons.queue_music_rounded,
                                neutralFallback: true,
                              ),
                            ),
                            title: Text(
                              playlist.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              '${playlist.songCount} 首 · ${playlist.sourceLabel}',
                            ),
                            trailing: exists
                                ? Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.check_circle_rounded,
                                        size: 16,
                                        color: theme.colorScheme.primary,
                                      ),
                                      const SizedBox(width: 4),
                                      Text(
                                        '已在歌单',
                                        style: theme.textTheme.labelSmall
                                            ?.copyWith(
                                              color: theme.colorScheme.primary,
                                            ),
                                      ),
                                    ],
                                  )
                                : Icon(
                                    Icons.add_circle_outline_rounded,
                                    color: theme.colorScheme.primary,
                                  ),
                            onTap: () => exists
                                ? _removeFromPlaylist(
                                    context,
                                    ref,
                                    playlist,
                                    song,
                                  )
                                : _addToPlaylist(context, ref, playlist, song),
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      );
    },
  );
}

Future<void> _addToPlaylist(
  BuildContext context,
  WidgetRef ref,
  LibraryPlaylist playlist,
  LibrarySong song,
) async {
  final navigator = Navigator.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final added = await ref
      .read(playlistsControllerProvider.notifier)
      .addSong(playlist.id, song);
  if (!context.mounted) {
    return;
  }

  navigator.pop();
  if (added) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('已添加到「${playlist.title}」')));
  }
}

Future<void> _removeFromPlaylist(
  BuildContext context,
  WidgetRef ref,
  LibraryPlaylist playlist,
  LibrarySong song,
) async {
  final navigator = Navigator.of(context);
  final messenger = ScaffoldMessenger.of(context);
  await ref
      .read(playlistsControllerProvider.notifier)
      .removeSong(playlist.id, librarySongKey(song));
  if (!context.mounted) {
    return;
  }

  navigator.pop();
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text('已从「${playlist.title}」移除')));
}

class _LeadingIcon extends StatelessWidget {
  const _LeadingIcon({required this.icon});

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: scheme.primaryContainer,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Icon(icon, size: 20, color: scheme.onPrimaryContainer),
    );
  }
}
