import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../shared/haptics/app_haptics.dart';
import '../../shared/widgets/circle_icon_button.dart';
import '../../shared/widgets/placeholder_view.dart';
import '../../shared/widgets/scroll_action_buttons.dart';
import '../accounts/accounts_controller.dart';
import '../accounts/platform_brand.dart';
import '../player/player_controller.dart';
import '../search/data/search_platform.dart';
import 'data/library_codec.dart';
import 'library_models.dart';
import 'playlists_controller.dart';
import 'widgets/entrance_reveal.dart';
import 'widgets/library_items.dart';
import 'widgets/playlist_detail_widgets.dart';
import 'widgets/swipe_action_row.dart';

/// 歌单详情：播放全部、拖动排序、左滑移除与编辑入口。
class PlaylistDetailPage extends ConsumerStatefulWidget {
  const PlaylistDetailPage({super.key, required this.playlistId});

  final String playlistId;

  @override
  ConsumerState<PlaylistDetailPage> createState() => _PlaylistDetailPageState();
}

class _PlaylistDetailPageState extends ConsumerState<PlaylistDetailPage> {
  /// 歌曲行（含行间距）的固定高度，用于定位正在播放的歌曲。
  static const double _songExtent = 80;

  /// 列表项错峰入场的窗口：进入页面 850ms 后关闭，之后排序或增删不再重播。
  bool _entranceActive = true;
  Timer? _entranceTimer;

  final ScrollController _scrollController = ScrollController();

  /// 歌单头部，定位歌曲时用它计算列表起点。
  final GlobalKey _headerKey = GlobalKey();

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

  @override
  Widget build(BuildContext context) {
    final playlist = ref.watch(
      playlistsControllerProvider.select(
        (state) => state.byId(widget.playlistId),
      ),
    );

    if (playlist == null) {
      return Scaffold(
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              PlaylistPageTopBar(onBack: () => context.pop()),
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

    // 未登录平台的歌曲置灰；账号读取完成前先按可播放展示，避免闪烁。
    final accountsState = ref.watch(accountsControllerProvider);
    final lockedCount = accountsState.loaded
        ? playlist.songs
              .where((song) => !accountsState.canPlay(song.platform))
              .length
        : 0;
    final playableCount = playlist.songCount - lockedCount;

    final currentKey = ref.watch(
      playerControllerProvider.select(
        (state) => state.track == null
            ? null
            : '${state.platform?.name}:${state.track!.id}',
      ),
    );
    final bottomPadding = MediaQuery.paddingOf(context).bottom + 24;
    final playingIndex = playlist.songs.indexWhere(
      (song) => librarySongKey(song) == currentKey,
    );

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            PlaylistPageTopBar(
              onBack: () => context.pop(),
              action: CircleIconButton(
                onPressed: () =>
                    context.push<void>('/playlists/${playlist.id}/edit'),
                tooltip: '编辑歌单',
                icon: Icons.edit_rounded,
              ),
            ),
            Expanded(
              child: Stack(
                children: [
                  if (playlist.songs.isEmpty)
                    SingleChildScrollView(
                      padding: EdgeInsets.fromLTRB(20, 0, 20, bottomPadding),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          PlaylistDetailHeader(
                            title: playlist.title,
                            creatorLabel: playlist.creatorLabel,
                            description: playlist.description,
                            songCount: playlist.songCount,
                            coverUrl: playlist.coverUrl,
                            coverPath: playlist.coverPath,
                            onPlayAll: null,
                            action: CircleIconButton(
                              onPressed: () => context.push<void>(
                                '/playlists/${playlist.id}/add',
                              ),
                              tooltip: '添加歌曲',
                              icon: Icons.add_rounded,
                            ),
                          ),
                          const PlaceholderView(
                            icon: Icons.library_music_outlined,
                            title: '歌单还是空的',
                            description: '长按播放页的收藏按钮，把正在播放的歌曲加进来。',
                          ),
                        ],
                      ),
                    )
                  else
                    ReorderableListView.builder(
                      scrollController: _scrollController,
                      itemExtent: _songExtent,
                      buildDefaultDragHandles: false,
                      padding: EdgeInsets.zero,
                      footer: SizedBox(height: bottomPadding),
                      header: Padding(
                        key: _headerKey,
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        child: PlaylistDetailHeader(
                          title: playlist.title,
                          creatorLabel: playlist.creatorLabel,
                          description: playlist.description,
                          songCount: playlist.songCount,
                          coverUrl: playlist.coverUrl,
                          coverPath: playlist.coverPath,
                          onPlayAll: playableCount > 0
                              ? () => _playAll(playlist)
                              : null,
                          note: lockedCount > 0
                              ? '$lockedCount 首歌曲所在平台未登录或账号已失效，'
                                    '播放队列会自动跳过。'
                              : null,
                          action: CircleIconButton(
                            onPressed: () => context.push<void>(
                              '/playlists/${playlist.id}/add',
                            ),
                            tooltip: '添加歌曲',
                            icon: Icons.add_rounded,
                          ),
                        ),
                      ),
                      itemCount: playlist.songs.length,
                      onReorderItem: (oldIndex, newIndex) => ref
                          .read(playlistsControllerProvider.notifier)
                          .reorderSongs(widget.playlistId, oldIndex, newIndex),
                      proxyDecorator: (child, index, animation) {
                        return AnimatedBuilder(
                          animation: animation,
                          builder: (context, child) => Transform.scale(
                            scale: 1 + 0.015 * animation.value,
                            child: child,
                          ),
                          child: child,
                        );
                      },
                      itemBuilder: (context, index) {
                        final song = playlist.songs[index];
                        final songKey = librarySongKey(song);

                        return EntranceReveal(
                          key: ValueKey(songKey),
                          order: index,
                          play: _entranceActive,
                          child: SwipeActionRow(
                            onRemove: () => ref
                                .read(playlistsControllerProvider.notifier)
                                .removeSong(widget.playlistId, songKey),
                            child: LibrarySongRow(
                              item: song,
                              isPlaying: songKey == currentKey,
                              isLocked:
                                  accountsState.loaded &&
                                  !accountsState.canPlay(song.platform),
                              onTap: () => _play(playlist, index),
                              trailing: SizedBox(
                                width: 40,
                                height: 40,
                                child: GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTap: () {},
                                  child: ReorderableDragStartListener(
                                    index: index,
                                    child: Listener(
                                      onPointerDown: (_) =>
                                          AppHaptics.selectionClick(),
                                      child: Icon(
                                        Icons.drag_indicator_rounded,
                                        size: 20,
                                        color: Theme.of(context)
                                            .colorScheme
                                            .onSurfaceVariant,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        );
                      },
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

  /// 等待账号状态读取完成，避免把尚未加载的账号误判为未登录。
  Future<AccountsState> _ensureAccounts() async {
    final state = ref.read(accountsControllerProvider);
    if (state.loaded) {
      return state;
    }
    await ref.read(accountsControllerProvider.notifier).ensureLoaded();
    return ref.read(accountsControllerProvider);
  }

  void _showLockedHint(SearchPlatform platform) {
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text('登录${platform.brandName}账号后才能播放这首歌曲')),
      );
  }

  void _showNoPlayableHint() {
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(content: Text('该歌单暂无可播放歌曲，请先在账号页登录对应平台账号')),
      );
  }

  Future<void> _play(LibraryPlaylist playlist, int index) async {
    if (index < 0 || index >= playlist.songs.length) {
      return;
    }
    final accounts = await _ensureAccounts();
    if (!mounted) {
      return;
    }
    final song = playlist.songs[index];
    if (!accounts.canPlay(song.platform)) {
      _showLockedHint(song.platform);
      return;
    }
    await _startPlaylist(playlist, index, accounts);
  }

  /// 从第一首当前可播放的歌曲开始播放。
  Future<void> _playAll(LibraryPlaylist playlist) async {
    final accounts = await _ensureAccounts();
    if (!mounted) {
      return;
    }
    final index = playlist.songs.indexWhere(
      (song) => accounts.canPlay(song.platform),
    );
    if (index < 0) {
      _showNoPlayableHint();
      return;
    }
    await _startPlaylist(playlist, index, accounts);
  }

  /// 用当前可播放的歌曲重建队列；未登录平台的歌曲直接跳过。
  Future<void> _startPlaylist(
    LibraryPlaylist playlist,
    int startIndex,
    AccountsState accounts,
  ) async {
    final tracks = <QueueTrack>[];
    var queueIndex = 0;
    for (var index = 0; index < playlist.songs.length; index++) {
      final item = playlist.songs[index];
      if (!accounts.canPlay(item.platform)) {
        continue;
      }
      if (index < startIndex) {
        queueIndex++;
      }
      tracks.add((platform: item.platform, song: item.song));
    }
    if (tracks.isEmpty) {
      _showNoPlayableHint();
      return;
    }

    final ok = await ref
        .read(playerControllerProvider.notifier)
        .playQueue(
          tracks: tracks,
          startIndex: queueIndex.clamp(0, tracks.length - 1).toInt(),
          sourceName: playlist.title,
        );
    if (ok || !mounted) {
      return;
    }
    final message = ref.read(playerControllerProvider).error ?? '获取播放地址失败';
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }
}
