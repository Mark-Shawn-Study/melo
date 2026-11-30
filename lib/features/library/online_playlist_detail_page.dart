import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../shared/widgets/circle_icon_button.dart';
import '../../shared/widgets/placeholder_view.dart';
import '../../shared/widgets/scroll_action_buttons.dart';
import '../accounts/accounts_controller.dart';
import '../accounts/data/platform_account.dart';
import '../player/player_controller.dart';
import '../settings/settings_category.dart';
import 'data/library_codec.dart';
import 'data/online_library_repository.dart';
import 'data/online_playlist_client.dart';
import 'library_models.dart';
import 'playlists_controller.dart';
import 'widgets/entrance_reveal.dart';
import 'widgets/library_items.dart';
import 'widgets/library_skeleton.dart';
import 'widgets/playlist_detail_widgets.dart';

/// 在线歌单详情：懒加载歌曲，支持本地排序与保存至本地歌单。
class OnlinePlaylistDetailPage extends ConsumerStatefulWidget {
  const OnlinePlaylistDetailPage({super.key, required this.playlist});

  final OnlinePlaylist playlist;

  @override
  ConsumerState<OnlinePlaylistDetailPage> createState() =>
      _OnlinePlaylistDetailPageState();
}

class _OnlinePlaylistDetailPageState
    extends ConsumerState<OnlinePlaylistDetailPage> {
  static const _pageSize = 50;

  /// 歌曲行（含行间距）的固定高度，用于定位正在播放的歌曲。
  static const double _songExtent = 80;

  final ScrollController _scrollController = ScrollController();
  final List<LibrarySong> _songs = [];
  final Set<String> _songKeys = {};

  /// 歌单头部，定位歌曲时用它计算列表起点。
  final GlobalKey _headerKey = GlobalKey();

  SongSort _sort = SongSort.titleAsc;
  int _total = 0;

  /// 列表接口可能没有描述，加载歌曲详情后会补全。
  String _description = '';

  /// 平台侧分页游标；与去重后的歌曲条数解耦，避免下架歌曲造成错页。
  int _serverOffset = 0;

  bool _initialLoading = true;
  bool _loadingMore = false;
  bool _hasMore = true;
  bool _saving = false;
  bool _loadingAll = false;

  /// 列表项错峰入场的窗口：首屏歌曲返回后开启，850ms 内构建的行逐项入场。
  bool _entranceActive = false;
  Timer? _entranceTimer;

  Object? _error;
  String? _moreError;
  int _requestSerial = 0;

  @override
  void initState() {
    super.initState();
    _total = widget.playlist.songCount;
    _description = widget.playlist.description;
    _scrollController.addListener(_handleScroll);
    _loadInitial();
  }

  @override
  void dispose() {
    _entranceTimer?.cancel();
    _scrollController
      ..removeListener(_handleScroll)
      ..dispose();
    super.dispose();
  }

  /// 开启一轮入场窗口，需在歌曲写入列表的同一个同步段内调用，
  /// 这样首次构建的歌曲行才会带上入场动画。
  void _startEntranceWindow() {
    _entranceTimer?.cancel();
    if (!_entranceActive) {
      setState(() => _entranceActive = true);
    }
    _entranceTimer = Timer(const Duration(milliseconds: 850), () {
      if (mounted) {
        setState(() => _entranceActive = false);
      }
    });
  }

  PlatformAccount? _account() {
    return ref
        .read(accountsControllerProvider)
        .accounts[widget.playlist.platform];
  }

  void _handleScroll() {
    if (!_scrollController.hasClients || _moreError != null) {
      return;
    }
    if (_scrollController.position.extentAfter < 1200) {
      _loadMore();
    }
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

  Future<void> _loadInitial() async {
    final account = _account();
    if (account == null) {
      setState(() {
        _initialLoading = false;
        _error = const OnlinePlaylistException(
          '账号登录已失效，请重新登录',
          sessionExpired: true,
        );
      });
      return;
    }

    final serial = ++_requestSerial;
    setState(() {
      _initialLoading = true;
      _loadingMore = false;
      _moreError = null;
      _error = null;
      _hasMore = true;
      _serverOffset = 0;
    });

    try {
      final page = await ref
          .read(onlineLibraryRepositoryProvider)
          .fetchTracks(account, widget.playlist, offset: 0, limit: _pageSize);
      if (!mounted || serial != _requestSerial) {
        return;
      }
      _startEntranceWindow();
      setState(() {
        _songs.clear();
        _songKeys.clear();
        for (final song in page.songs) {
          if (_songKeys.add(librarySongKey(song))) {
            _songs.add(song);
          }
        }
        if (page.total > 0) {
          _total = page.total;
        }
        if (page.description.isNotEmpty) {
          _description = page.description;
        }
        _serverOffset = page.nextOffset;
        _hasMore = page.hasMore;
        _initialLoading = false;
      });
    } catch (error) {
      if (!mounted || serial != _requestSerial) {
        return;
      }
      setState(() {
        _initialLoading = false;
        _error = error;
      });
    }
  }

  Future<void> _loadMore() async {
    if (_initialLoading || _loadingMore || _loadingAll || !_hasMore) {
      return;
    }
    final account = _account();
    if (account == null) {
      return;
    }

    final serial = _requestSerial;
    setState(() {
      _loadingMore = true;
      _moreError = null;
    });

    try {
      final page = await ref
          .read(onlineLibraryRepositoryProvider)
          .fetchTracks(
            account,
            widget.playlist,
            offset: _serverOffset,
            limit: _pageSize,
          );
      if (!mounted || serial != _requestSerial) {
        return;
      }
      setState(() {
        for (final song in page.songs) {
          if (_songKeys.add(librarySongKey(song))) {
            _songs.add(song);
          }
        }
        if (page.total > 0) {
          _total = page.total;
        }
        _serverOffset = page.nextOffset;
        _hasMore = page.hasMore;
        _loadingMore = false;
      });
    } catch (error) {
      if (!mounted || serial != _requestSerial) {
        return;
      }
      setState(() {
        _loadingMore = false;
        _moreError = _errorText(error);
      });
    }
  }

  List<LibrarySong> get _sortedSongs {
    final songs = List<LibrarySong>.of(_songs);
    songs.sort(_sort.compare);
    return songs;
  }

  Future<void> _play(int index) async {
    final songs = _sortedSongs;
    if (songs.isEmpty) {
      return;
    }
    final tracks = [
      for (final item in songs) (platform: item.platform, song: item.song),
    ];
    final ok = await ref
        .read(playerControllerProvider.notifier)
        .playQueue(
          tracks: tracks,
          startIndex: index.clamp(0, songs.length - 1),
          sourceName: widget.playlist.title,
        );
    if (ok || !mounted) {
      return;
    }
    final message = ref.read(playerControllerProvider).error ?? '获取播放地址失败';
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _playAll() async {
    if (_loadingAll) {
      return;
    }
    final songs = _sortedSongs;
    if (songs.isEmpty) {
      return;
    }

    // 页面可能在后台加载剩余歌曲时被销毁；提前捕获容器，
    // 让队列追加不依赖当前 widget 的 ref 生命周期。
    final container = ProviderScope.containerOf(context, listen: false);
    // 先播放已加载的首屏，剩余歌曲在后台加载并追加到队列。
    final playFuture = _play(0);
    if (!_hasMore) {
      await playFuture;
      return;
    }

    final account = _account();
    if (account == null) {
      await playFuture;
      return;
    }

    setState(() => _loadingAll = true);
    try {
      final remaining = await ref
          .read(onlineLibraryRepositoryProvider)
          .fetchAllTracks(account, widget.playlist, startOffset: _serverOffset);

      final extra = <LibrarySong>[];
      for (final song in remaining) {
        if (_songKeys.add(librarySongKey(song))) {
          extra.add(song);
        }
      }
      extra.sort(_sort.compare);

      await playFuture;
      // 用户可能在加载期间切到了别的歌单，只在队列仍是本歌单时追加。
      final player = container.read(playerControllerProvider);
      final sameQueue =
          player.queueSourceName == widget.playlist.title &&
          player.queue.isNotEmpty &&
          player.queue.first.song.id == songs.first.song.id;
      if (sameQueue) {
        container.read(playerControllerProvider.notifier).appendToQueue([
          for (final item in extra) (platform: item.platform, song: item.song),
        ]);
      }

      if (!mounted) {
        return;
      }
      setState(() {
        _songs.addAll(extra);
        _total = _songs.length;
        _serverOffset = _songs.length;
        _hasMore = false;
      });
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('加载剩余歌曲失败：${_errorText(error)}')),
        );
      }
      await playFuture;
    } finally {
      if (mounted) {
        setState(() => _loadingAll = false);
      }
    }
  }

  Future<void> _saveToLocal() async {
    if (_saving) {
      return;
    }
    final account = _account();
    if (account == null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('账号登录已失效，请重新登录')));
      return;
    }

    setState(() => _saving = true);
    try {
      final songs = await ref
          .read(onlineLibraryRepositoryProvider)
          .fetchAllTracks(account, widget.playlist);
      if (songs.isEmpty) {
        throw const OnlinePlaylistException('这个歌单没有可保存的歌曲');
      }
      final created = await ref
          .read(playlistsControllerProvider.notifier)
          .createWithSongs(
            widget.playlist.title,
            songs,
            description: _description,
            source: PlaylistSource.online,
            sourcePlatform: widget.playlist.platform,
            sourcePlaylistId: widget.playlist.id,
          );
      if (!mounted) {
        return;
      }
      if (created == null) {
        throw const OnlinePlaylistException('创建本地歌单失败');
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
          .showSnackBar(SnackBar(content: Text('保存失败：${_errorText(error)}')));
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  String _errorText(Object error) {
    if (error is OnlinePlaylistException) {
      return error.message;
    }
    return '请检查网络后重试（$error）';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final account = ref.watch(
      accountsControllerProvider.select(
        (state) => state.accounts[widget.playlist.platform],
      ),
    );
    ref.listen(
      accountsControllerProvider.select(
        (state) => state.accounts[widget.playlist.platform],
      ),
      (previous, next) {
        // 首次恢复账号或用户在账号页重新登录后，自动重试加载。
        if (next != null && (previous == null || _error != null)) {
          _loadInitial();
        }
      },
    );

    final songs = _sortedSongs;
    final count = _total > 0 ? _total : widget.playlist.songCount;
    final currentKey = ref.watch(
      playerControllerProvider.select(
        (state) => state.track == null
            ? null
            : '${state.platform?.name}:${state.track!.id}',
      ),
    );
    final bottomPadding = MediaQuery.paddingOf(context).bottom + 24;
    final canOperate = account != null;
    final playingIndex = songs.indexWhere(
      (song) => librarySongKey(song) == currentKey,
    );

    return Scaffold(
      backgroundColor: scheme.surface,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            PlaylistPageTopBar(
              onBack: () => context.pop(),
              action: canOperate ? _buildSaveAction() : null,
            ),
            Expanded(
              child: Stack(
                children: [
                  CustomScrollView(
                    controller: _scrollController,
                    slivers: [
                      SliverPadding(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        sliver: SliverToBoxAdapter(
                          child: PlaylistDetailHeader(
                            key: _headerKey,
                            title: widget.playlist.title,
                            creatorLabel: widget.playlist.platform.label,
                            description: _description,
                            songCount: count,
                            coverUrl: widget.playlist.coverUrl,
                            onPlayAll:
                                songs.isEmpty || _loadingAll || !canOperate
                                ? null
                                : _playAll,
                            action: _buildSortAction(),
                          ),
                        ),
                      ),
                      if (_initialLoading)
                        const SliverToBoxAdapter(
                          child: LibrarySkeletonRows(rowCount: 8),
                        )
                      else if (_error != null)
                        SliverFillRemaining(
                          hasScrollBody: false,
                          child: _buildErrorState(),
                        )
                      else if (songs.isEmpty)
                        const SliverFillRemaining(
                          hasScrollBody: false,
                          child: PlaceholderView(
                            icon: Icons.queue_music_rounded,
                            title: '歌单是空的',
                            description: '这个在线歌单还没有歌曲。',
                          ),
                        )
                      else ...[
                        SliverList.builder(
                          itemCount: songs.length,
                          itemBuilder: (context, index) {
                            final song = songs[index];
                            final songKey = librarySongKey(song);
                            return EntranceReveal(
                              key: ValueKey(songKey),
                              order: index,
                              play: _entranceActive,
                              child: LibrarySongRow(
                                item: song,
                                isPlaying: songKey == currentKey,
                                onTap: () => _play(index),
                              ),
                            );
                          },
                        ),
                        if (_loadingMore)
                          const SliverToBoxAdapter(child: _LoadingMoreFooter())
                        else if (_moreError != null)
                          SliverToBoxAdapter(
                            child: _LoadMoreErrorFooter(
                              message: _moreError!,
                              onRetry: _loadMore,
                            ),
                          ),
                        SliverToBoxAdapter(
                          child: SizedBox(height: bottomPadding),
                        ),
                      ],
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

  Widget _buildSaveAction() {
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
      onPressed: _saveToLocal,
      tooltip: '保存至本地',
      icon: Icons.save_alt_rounded,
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

  Widget _buildErrorState() {
    final error = _error;
    final expired = error is OnlinePlaylistException && error.sessionExpired;
    final theme = Theme.of(context);

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              expired ? Icons.link_off_rounded : Icons.cloud_off_rounded,
              size: 56,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(height: 16),
            Text(
              expired ? '登录已失效' : '歌单加载失败',
              style: theme.textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            Text(
              error == null ? '请稍后重试。' : _errorText(error),
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: expired
                  ? () => context.push<void>(SettingsCategory.accounts.path)
                  : _loadInitial,
              icon: Icon(expired ? Icons.link_rounded : Icons.refresh_rounded),
              label: Text(expired ? '去账号页' : '重试'),
            ),
          ],
        ),
      ),
    );
  }
}

/// 直接从外部打开（例如进程被回收）时缺少歌单上下文。
class OnlinePlaylistUnavailablePage extends StatelessWidget {
  const OnlinePlaylistUnavailablePage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            PlaylistPageTopBar(onBack: () => context.pop()),
            const Expanded(
              child: PlaceholderView(
                icon: Icons.queue_music_rounded,
                title: '歌单不可用',
                description: '请返回音乐库，重新选择在线歌单。',
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LoadingMoreFooter extends StatelessWidget {
  const _LoadingMoreFooter();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: 18),
      child: Center(
        child: SizedBox(
          width: 22,
          height: 22,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      ),
    );
  }
}

class _LoadMoreErrorFooter extends StatelessWidget {
  const _LoadMoreErrorFooter({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 18),
      child: Center(
        child: TextButton.icon(
          onPressed: onRetry,
          icon: const Icon(Icons.refresh_rounded, size: 18),
          label: Text('$message，点击重试', textAlign: TextAlign.center),
        ),
      ),
    );
  }
}
