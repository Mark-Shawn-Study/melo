import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/network/http_headers.dart';
import '../../shared/widgets/circle_icon_button.dart';
import '../../shared/widgets/cover_art.dart';
import '../../shared/widgets/page_header.dart';
import '../../shared/widgets/placeholder_view.dart';
import '../library/widgets/swipe_action_row.dart';
import '../player/player_controller.dart';
import 'data/listening_history_entry.dart';
import 'listening_history_controller.dart';

/// 「最近播放」全量列表，按播放时间倒序展示本地收听历史。
class RecentlyPlayedPage extends ConsumerWidget {
  const RecentlyPlayedPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final history = ref.watch(listeningHistoryControllerProvider);
    final currentKey = ref.watch(
      playerControllerProvider.select(
        (state) => state.track == null
            ? null
            : '${state.platform?.name}:${state.track!.id}',
      ),
    );

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            PageHeader(
              title: '最近播放',
              leading: CircleIconButton(
                onPressed: () => context.pop(),
                tooltip: '返回',
                icon: Icons.arrow_back_rounded,
              ),
            ),
            Expanded(
              child: history.entries.isEmpty
                  ? const PlaceholderView(
                      icon: Icons.history_rounded,
                      title: '还没有收听记录',
                      description: '播放过的歌曲会自动记录在这里。',
                    )
                  : ListView.separated(
                      padding: EdgeInsets.fromLTRB(
                        14,
                        4,
                        14,
                        MediaQuery.paddingOf(context).bottom + 24,
                      ),
                      itemCount: history.entries.length,
                      separatorBuilder: (context, index) =>
                          const SizedBox(height: 4),
                      itemBuilder: (context, index) {
                        final entry = history.entries[index];
                        return SwipeActionRow(
                          onRemove: () => ref
                              .read(listeningHistoryControllerProvider.notifier)
                              .remove(entry),
                          child: _HistoryTile(
                            entry: entry,
                            isCurrent: entry.key == currentKey,
                            onTap: () =>
                                _play(context, ref, history.entries, index),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }

  static Future<void> _play(
    BuildContext context,
    WidgetRef ref,
    List<ListeningHistoryEntry> entries,
    int index,
  ) async {
    final tracks = [
      for (final entry in entries) (platform: entry.platform, song: entry.song),
    ];
    final ok = await ref
        .read(playerControllerProvider.notifier)
        .playQueue(tracks: tracks, startIndex: index, sourceName: '最近播放');
    if (ok || !context.mounted) {
      return;
    }
    final message = ref.read(playerControllerProvider).error ?? '获取播放地址失败';
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }
}

class _HistoryTile extends StatelessWidget {
  const _HistoryTile({
    required this.entry,
    required this.isCurrent,
    required this.onTap,
  });

  final ListeningHistoryEntry entry;
  final bool isCurrent;
  final VoidCallback onTap;

  static const _coverSize = 52.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
        child: Row(
          children: [
            _HistoryCover(entry: entry),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    entry.song.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: isCurrent ? scheme.primary : null,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    entry.song.artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  _relativeTime(entry.playedAt),
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: scheme.onSurfaceVariant.withValues(alpha: 0.9),
                  ),
                ),
                if (entry.playCount > 1) ...[
                  const SizedBox(height: 4),
                  Text(
                    '播放 ${entry.playCount} 次',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: scheme.onSurfaceVariant.withValues(alpha: 0.7),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  static String _relativeTime(DateTime time) {
    final diff = DateTime.now().difference(time);
    if (diff.inMinutes < 1) {
      return '刚刚';
    }
    if (diff.inMinutes < 60) {
      return '${diff.inMinutes} 分钟前';
    }
    if (diff.inHours < 24) {
      return '${diff.inHours} 小时前';
    }
    if (diff.inDays < 30) {
      return '${diff.inDays} 天前';
    }
    return '${time.year}/${time.month}/${time.day}';
  }
}

class _HistoryCover extends StatelessWidget {
  const _HistoryCover({required this.entry});

  final ListeningHistoryEntry entry;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fallback = const SongCoverFallback();
    final url = entry.song.coverUrl;

    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: SizedBox(
        width: _HistoryTile._coverSize,
        height: _HistoryTile._coverSize,
        child: url == null || url.isEmpty
            ? fallback
            : CachedNetworkImage(
                imageUrl: url,
                httpHeaders: coverImageHeaders,
                fit: BoxFit.cover,
                memCacheWidth: 156,
                fadeInDuration: const Duration(milliseconds: 150),
                placeholder: (context, url) =>
                    ColoredBox(color: scheme.surfaceContainerHighest),
                errorWidget: (context, url, error) => fallback,
              ),
      ),
    );
  }
}
