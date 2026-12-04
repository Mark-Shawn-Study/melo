import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../shared/widgets/circle_icon_button.dart';
import '../../shared/widgets/placeholder_view.dart';
import '../../shared/widgets/scroll_action_buttons.dart';
import '../library/data/library_codec.dart';
import '../library/library_models.dart';
import '../library/playlists_controller.dart';
import '../library/widgets/library_items.dart';
import '../library/widgets/playlist_detail_widgets.dart';
import '../player/player_controller.dart';
import 'daily_recommendation_controller.dart';
import 'data/recommendation/daily_recommendation_models.dart';
import 'data/rem_default_playlist_repository.dart';

/// 首页「你的 REM」歌单详情：展示当天的全部推荐曲目，可整体保存为本地歌单。
class RemPlaylistPage extends ConsumerStatefulWidget {
  const RemPlaylistPage({super.key});

  @override
  ConsumerState<RemPlaylistPage> createState() => _RemPlaylistPageState();
}

class _RemPlaylistPageState extends ConsumerState<RemPlaylistPage> {
  /// 歌曲行（含行间距）的固定高度，用于定位正在播放的歌曲。
  static const double _songExtent = 80;

  final ScrollController _scrollController = ScrollController();

  /// 歌单头部，定位歌曲时用它计算列表起点。
  final GlobalKey _headerKey = GlobalKey();

  SongSort _sort = SongSort.titleAsc;
  bool _saving = false;

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  /// 把 [index] 处的歌曲滚到列表顶部附近。
  void _scrollToSong(int index) {
    if (!_scrollController.hasClients) {
      return;
    }
    final header = _headerKey.currentContext?.findRenderObject();
    final headerExtent = header is RenderBox ? header.size.height : 0.0;
    final target = (headerExtent + index * _songExtent - 12)
        .clamp(0.0, _scrollController.position.maxScrollExtent)
        .toDouble();
    _scrollController.animateTo(
      target,
      duration: const Duration(milliseconds: 460),
      curve: Curves.easeOutCubic,
    );
  }

  List<RecommendedTrack> _sortedTracks(List<RecommendedTrack> tracks) {
    final sorted = List<RecommendedTrack>.of(tracks);
    sorted.sort(
      (a, b) => _sort.compare(
        (platform: a.platform, song: a.song),
        (platform: b.platform, song: b.song),
      ),
    );
    return sorted;
  }

  Future<void> _play(
    List<RecommendedTrack> tracks,
    int index,
    String sourceId,
  ) async {
    if (tracks.isEmpty) {
      return;
    }
    final ok = await ref
        .read(playerControllerProvider.notifier)
        .playQueue(
          tracks: [
            for (final track in tracks)
              (platform: track.platform, song: track.song),
          ],
          startIndex: index.clamp(0, tracks.length - 1),
          sourceName: '你的 REM',
          sourceId: sourceId,
        );
    if (ok || !mounted) {
      return;
    }
    final message = ref.read(playerControllerProvider).error ?? '获取播放地址失败';
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _saveToLocal(DailyRecommendation recommendation) async {
    if (_saving || recommendation.tracks.isEmpty) {
      return;
    }

    setState(() => _saving = true);
    try {
      final songs = [
        for (final track in recommendation.tracks)
          (platform: track.platform, song: track.song),
      ];
      final created = await ref
          .read(playlistsControllerProvider.notifier)
          .createWithSongs(
            _playlistTitle(
              recommendation.generatedAt,
              isFallback: recommendation.isFallback,
            ),
            songs,
            description: _playlistDescription(
              recommendation.generatedAt,
              songs.length,
              isFallback: recommendation.isFallback,
            ),
            source: PlaylistSource.system,
            sourcePlaylistId: _systemSourceId(
              recommendation.generatedAt,
              isFallback: recommendation.isFallback,
              tracks: recommendation.tracks,
            ),
          );
      if (!mounted) {
        return;
      }
      if (created == null) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('保存失败，请稍后重试')));
        return;
      }
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text('已保存「${created.title}」，共 ${created.songCount} 首'),
          ),
        );
    } catch (error) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('保存失败：$error')));
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  /// 歌单展示名：默认歌单固定为「推荐的歌单」，每日回忆用日期区分。
  ///
  /// 页面标题与保存到本地的歌单名称共用，歌单 ID 不对外展示。
  String _playlistTitle(DateTime date, {bool isFallback = false}) {
    if (isFallback) {
      return '推荐的歌单';
    }
    final month = date.month.toString().padLeft(2, '0');
    final day = date.day.toString().padLeft(2, '0');
    return '${date.year}/$month/$day REM';
  }

  /// 默认歌单使用固定说明，每日回忆使用日期与歌曲数。
  String _playlistDescription(
    DateTime date,
    int songCount, {
    bool isFallback = false,
  }) {
    if (isFallback) {
      return remFallbackPlaylistDescription;
    }
    final month = date.month.toString().padLeft(2, '0');
    final day = date.day.toString().padLeft(2, '0');
    return '${date.year}年$month月$day日的REM歌单，共$songCount首歌曲';
  }

  /// 系统歌单的来源标识；保存到本地时仍会分配系统生成的歌单 ID。
  ///
  /// 默认歌单内容会随服务端配置更新，来源标识写入日期与内容指纹，
  /// 让用户保存的每一版默认歌单拥有不同的唯一标识。
  String _systemSourceId(
    DateTime date, {
    bool isFallback = false,
    List<RecommendedTrack> tracks = const [],
  }) {
    final month = date.month.toString().padLeft(2, '0');
    final day = date.day.toString().padLeft(2, '0');
    final dateKey = '${date.year}-$month-$day';
    if (!isFallback) {
      return 'rem:$dateKey';
    }
    final version = tracks.map((track) => track.key).join('|');
    return 'rem-default:$dateKey:${version.isEmpty ? 'empty' : version}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final recommendation = ref.watch(dailyRecommendationProvider);
    final daily = recommendation.value;
    final tracks = daily?.tracks ?? const <RecommendedTrack>[];
    final sortedTracks = _sortedTracks(tracks);
    final loading = recommendation.isLoading && daily == null;
    final failed = recommendation.hasError && daily == null;
    final currentKey = ref.watch(
      playerControllerProvider.select(
        (state) => state.track == null
            ? null
            : '${state.platform?.name}:${state.track!.id}',
      ),
    );
    final bottomPadding = MediaQuery.paddingOf(context).bottom + 24;
    final generatedAt = daily?.generatedAt ?? DateTime.now();
    final isFallback = daily?.isFallback ?? false;
    // 播放队列归属标识：首页据此判断当前队列是否仍来自这份推荐。
    final sourceId = daily?.playbackSourceId ?? '';
    final playingIndex = sortedTracks.indexWhere(
      (track) =>
          librarySongKey((platform: track.platform, song: track.song)) ==
          currentKey,
    );

    return Scaffold(
      backgroundColor: scheme.surface,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            PlaylistPageTopBar(
              onBack: () => context.pop(),
              action: daily == null || tracks.isEmpty
                  ? null
                  : _buildSaveAction(daily),
            ),
            Expanded(
              child: Stack(
                children: [
                  if (loading)
                    const Center(child: CircularProgressIndicator())
                  else if (failed)
                    _buildErrorState()
                  else if (tracks.isEmpty)
                    const PlaceholderView(
                      icon: Icons.nightlight_round,
                      title: '还没有回忆',
                      description: '多听几首歌，这里每天会为你打捞一段回忆。',
                    )
                  else
                    CustomScrollView(
                      controller: _scrollController,
                      slivers: [
                        SliverPadding(
                          padding: const EdgeInsets.symmetric(horizontal: 20),
                          sliver: SliverToBoxAdapter(
                            child: PlaylistDetailHeader(
                              key: _headerKey,
                              title: _playlistTitle(
                                generatedAt,
                                isFallback: isFallback,
                              ),
                              creatorLabel: 'Melo',
                              description: _playlistDescription(
                                generatedAt,
                                tracks.length,
                                isFallback: isFallback,
                              ),
                              songCount: tracks.length,
                              coverUrl: tracks.first.song.coverUrl,
                              onPlayAll: () => _play(sortedTracks, 0, sourceId),
                              action: _buildSortAction(),
                            ),
                          ),
                        ),
                        SliverList.builder(
                          itemCount: sortedTracks.length,
                          itemBuilder: (context, index) {
                            final track = sortedTracks[index];
                            final song = (
                              platform: track.platform,
                              song: track.song,
                            );
                            return LibrarySongRow(
                              item: song,
                              isPlaying: librarySongKey(song) == currentKey,
                              onTap: () => _play(sortedTracks, index, sourceId),
                            );
                          },
                        ),
                        SliverToBoxAdapter(
                          child: SizedBox(height: bottomPadding),
                        ),
                      ],
                    ),
                  Positioned(
                    right: 16,
                    bottom: bottomPadding,
                    child: ScrollActionButtons(
                      controller: _scrollController,
                      onLocate: playingIndex >= 0
                          ? () => _scrollToSong(playingIndex)
                          : null,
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

  Widget _buildSortAction() {
    return MenuAnchor(
      alignmentOffset: const Offset(0, 4),
      menuChildren: [
        for (final sort in SongSort.values)
          MenuItemButton(
            leadingIcon: Icon(sort.icon, size: 18),
            trailingIcon: sort == _sort
                ? const Icon(Icons.check_rounded, size: 18)
                : null,
            onPressed: () => setState(() => _sort = sort),
            child: Text(sort.label),
          ),
      ],
      builder: (context, controller, child) => CircleIconButton(
        onPressed: () =>
            controller.isOpen ? controller.close() : controller.open(),
        tooltip: '排序',
        icon: Icons.sort_rounded,
      ),
    );
  }

  Widget _buildSaveAction(DailyRecommendation recommendation) {
    if (_saving) {
      return const SizedBox(
        width: 40,
        height: 40,
        child: Padding(
          padding: EdgeInsets.all(10),
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      );
    }
    return CircleIconButton(
      onPressed: () => _saveToLocal(recommendation),
      tooltip: '保存至本地',
      icon: Icons.save_alt_rounded,
    );
  }

  Widget _buildErrorState() {
    final theme = Theme.of(context);

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.cloud_off_rounded,
              size: 56,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(height: 16),
            Text('回忆加载失败', style: theme.textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(
              '请检查网络后重试。',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: () => ref.invalidate(dailyRecommendationProvider),
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('重试'),
            ),
          ],
        ),
      ),
    );
  }
}
