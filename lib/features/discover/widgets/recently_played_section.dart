import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/http_headers.dart';
import '../../../core/theme/cover_theme.dart';
import '../../../shared/widgets/cover_art.dart';
import '../../history/data/listening_history_entry.dart';
import '../../history/listening_history_controller.dart';
import '../../player/player_controller.dart';

const _pillHeight = 58.0;
const _pillSpacing = 8.0;
const _rowCount = 3;
const _maxPills = 10;
const _artSize = 38.0;
const _widthSteps = [148.0, 166.0, 184.0, 202.0, 220.0];

/// 发现页「最近播放」：三行错落排布的胶囊，封面取色决定底色。
///
/// 数据来自本地收听历史，点击胶囊直接播放对应歌曲。
class RecentlyPlayedSection extends ConsumerWidget {
  const RecentlyPlayedSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final history = ref.watch(listeningHistoryControllerProvider);
    final currentKey = ref.watch(
      playerControllerProvider.select(
        (state) => state.track == null
            ? null
            : '${state.platform?.name}:${state.track!.id}',
      ),
    );

    final entries = history.entries.take(_maxPills).toList();
    final tracks = [
      for (final entry in entries) (platform: entry.platform, song: entry.song),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Row(
            children: [
              Text(
                '最近播放',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
              if (entries.isNotEmpty)
                _OpenAllButton(
                  onTap: () => context.push<void>('/recently-played'),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (!history.loaded && entries.isEmpty)
          const SizedBox(height: 190)
        else if (entries.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 14),
            child: _EmptyHistoryHint(),
          )
        else
          _PillBoard(
            entries: entries,
            currentKey: currentKey,
            onPlay: (entry) {
              final index = entries.indexOf(entry);
              if (index >= 0) {
                _play(context, ref, tracks, index);
              }
            },
          ),
      ],
    );
  }

  static Future<void> _play(
    BuildContext context,
    WidgetRef ref,
    List<QueueTrack> tracks,
    int index,
  ) async {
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

class _OpenAllButton extends StatelessWidget {
  const _OpenAllButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Material(
      color: scheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          width: 64,
          height: 40,
          child: Icon(
            Icons.arrow_forward_rounded,
            size: 20,
            color: scheme.secondary,
          ),
        ),
      ),
    );
  }
}

class _EmptyHistoryHint extends StatelessWidget {
  const _EmptyHistoryHint();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Container(
      height: 72,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        children: [
          Icon(Icons.history_rounded, size: 20, color: scheme.onSurfaceVariant),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '播放过的歌曲会记录在这里',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PillBoard extends StatelessWidget {
  const _PillBoard({
    required this.entries,
    required this.currentKey,
    required this.onPlay,
  });

  final List<ListeningHistoryEntry> entries;
  final String? currentKey;
  final ValueChanged<ListeningHistoryEntry> onPlay;

  @override
  Widget build(BuildContext context) {
    final rowCount = math.min(_rowCount, entries.length);
    final rows = _buildRows(entries, rowCount);
    final boardWidth = rows.fold<double>(
      0,
      (max, row) => math.max(max, row.width),
    );
    final boardHeight =
        rows.length * _pillHeight + (rows.length - 1) * _pillSpacing;

    return SizedBox(
      height: boardHeight,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: SizedBox(
          width: boardWidth,
          child: Column(
            children: [
              for (var rowIndex = 0; rowIndex < rows.length; rowIndex++) ...[
                if (rowIndex > 0) const SizedBox(height: _pillSpacing),
                SizedBox(
                  height: _pillHeight,
                  child: Row(
                    children: [
                      for (
                        var index = 0;
                        index < rows[rowIndex].slots.length;
                        index++
                      ) ...[
                        if (index > 0) const SizedBox(width: _pillSpacing),
                        _pill(rows[rowIndex].slots[index]),
                      ],
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _pill(_PillSlot slot) {
    return SizedBox(
      width: slot.width,
      height: _pillHeight,
      child: _RecentPill(
        key: ValueKey(slot.entry.key),
        entry: slot.entry,
        isCurrent: slot.entry.key == currentKey,
        onTap: () => onPlay(slot.entry),
      ),
    );
  }

  /// 按列填充，形成顶部多、底部少的错落感。
  static List<_PillRow> _buildRows(
    List<ListeningHistoryEntry> entries,
    int rowCount,
  ) {
    final targets = _rowTargets(entries.length, rowCount);
    final rows = List.generate(rowCount, (_) => _PillRow());

    var index = 0;
    for (var column = 0; column < targets.first; column++) {
      for (var row = 0; row < rowCount; row++) {
        if (index >= entries.length) {
          break;
        }
        if (column >= targets[row]) {
          continue;
        }
        final entry = entries[index++];
        rows[row].slots.add(_PillSlot(entry: entry, width: _pillWidth(entry)));
      }
    }
    return rows;
  }

  static List<int> _rowTargets(int total, int rowCount) {
    final base = total ~/ rowCount;
    final remainder = total % rowCount;
    return [
      for (var index = 0; index < rowCount; index++)
        base + (remainder > index ? 1 : 0),
    ];
  }

  /// 文案越长胶囊越宽，避免标题被过早截断。
  static double _pillWidth(ListeningHistoryEntry entry) {
    final weighted =
        entry.song.title.trim().length + entry.song.artist.trim().length * 0.55;
    final step = switch (weighted) {
      < 18 => 0,
      < 28 => 1,
      < 40 => 2,
      < 54 => 3,
      _ => 4,
    };
    return _widthSteps[step];
  }
}

class _PillRow {
  final List<_PillSlot> slots = [];

  double get width {
    if (slots.isEmpty) {
      return 0;
    }
    final total = slots.fold<double>(0, (sum, slot) => sum + slot.width);
    return total + (slots.length - 1) * _pillSpacing;
  }
}

class _PillSlot {
  const _PillSlot({required this.entry, required this.width});

  final ListeningHistoryEntry entry;
  final double width;
}

class _RecentPill extends StatefulWidget {
  const _RecentPill({
    super.key,
    required this.entry,
    required this.isCurrent,
    required this.onTap,
  });

  final ListeningHistoryEntry entry;
  final bool isCurrent;
  final VoidCallback onTap;

  @override
  State<_RecentPill> createState() => _RecentPillState();
}

class _RecentPillState extends State<_RecentPill> {
  late Future<CoverTheme> _theme;

  Future<CoverTheme> _load(String? url) {
    if (url == null || url.isEmpty) {
      return Future.value(CoverTheme.fallback);
    }
    return CoverTheme.load(url);
  }

  @override
  void initState() {
    super.initState();
    _theme = _load(widget.entry.song.coverUrl);
  }

  @override
  void didUpdateWidget(covariant _RecentPill oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.entry.song.coverUrl != widget.entry.song.coverUrl) {
      _theme = _load(widget.entry.song.coverUrl);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final entry = widget.entry;

    return FutureBuilder<CoverTheme>(
      future: _theme,
      builder: (context, snapshot) {
        final coverTheme =
            snapshot.data ??
            CoverTheme.cached(entry.song.coverUrl) ??
            CoverTheme.fallback;
        final scheme = coverTheme.schemeFor(theme.brightness);
        final titleColor = scheme.onPrimaryContainer;

        return Semantics(
          button: true,
          label: '${entry.song.title} · ${entry.song.artist}',
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 280),
            curve: Curves.easeOutCubic,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: scheme.primaryContainer,
              borderRadius: BorderRadius.circular(
                widget.isCurrent ? 14 : _pillHeight / 2,
              ),
            ),
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                onTap: widget.onTap,
                child: Padding(
                  padding: EdgeInsets.only(
                    left: (_pillHeight - _artSize) / 2,
                    right: 14,
                  ),
                  child: Row(
                    children: [
                      _PillArt(entry: entry),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              entry.song.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleSmall?.copyWith(
                                color: titleColor,
                              ),
                            ),
                            const SizedBox(height: 1),
                            Text(
                              entry.song.artist,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: titleColor.withValues(alpha: 0.8),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _PillArt extends StatelessWidget {
  const _PillArt({required this.entry});

  final ListeningHistoryEntry entry;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fallback = const SongCoverFallback();
    final url = entry.song.coverUrl;

    return ClipOval(
      child: SizedBox(
        width: _artSize,
        height: _artSize,
        child: url == null || url.isEmpty
            ? fallback
            : CachedNetworkImage(
                imageUrl: url,
                httpHeaders: coverImageHeaders,
                fit: BoxFit.cover,
                memCacheWidth: 114,
                fadeInDuration: const Duration(milliseconds: 150),
                placeholder: (context, url) =>
                    ColoredBox(color: scheme.surfaceContainerHighest),
                errorWidget: (context, url, error) => fallback,
              ),
      ),
    );
  }
}
