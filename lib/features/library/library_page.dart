import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../shared/layout/bottom_chrome.dart';
import '../../shared/widgets/platform_switch_button.dart';
import '../../shared/widgets/scroll_action_buttons.dart';
import '../../shared/widgets/segmented_tabs.dart';
import '../accounts/accounts_controller.dart';
import '../accounts/platform_brand.dart';
import '../player/player_controller.dart';
import '../search/data/search_platform.dart';
import '../settings/settings_category.dart';
import '../settings/settings_controller.dart';
import 'data/online_library_repository.dart';
import 'data/online_playlist_client.dart';
import 'favorites_controller.dart';
import 'library_models.dart';
import 'playlists_controller.dart';
import 'widgets/entrance_reveal.dart';
import 'widgets/library_items.dart';
import 'widgets/library_skeleton.dart';
import 'widgets/swipe_action_row.dart';

/// 音乐库：收藏 / 歌单 / 在线歌单浏览。
///
/// 版式沿用 SPICaMusic 的「音乐」页：大标题随滚动收进顶栏、胶囊分段滑块、
/// 搜索胶囊与右侧操作按钮。收藏与歌单读取本地数据；在线分段展示所选平台
/// 账号的歌单，并复用搜索胶囊做本地过滤。
class LibraryPage extends ConsumerStatefulWidget {
  const LibraryPage({super.key});

  @override
  ConsumerState<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends ConsumerState<LibraryPage> {
  /// 大标题完全收进顶栏所需的滚动距离。
  static const double _collapseDistance = 100;

  /// 顶栏高度，与内容顶部留白保持一致。
  static const double _topBarHeight = 56;

  /// 歌曲行（含行间距）的固定高度，用于定位正在播放的歌曲。
  static const double _songExtent = 80;

  final ScrollController _scrollController = ScrollController();
  final TextEditingController _searchController = TextEditingController();
  final ValueNotifier<double> _collapse = ValueNotifier<double>(0);

  /// 刊头到列表之间的头部内容，定位歌曲时用它计算列表起点。
  final GlobalKey _headerKey = GlobalKey();

  LibraryTab _tab = LibraryTab.favorites;
  SongSort _songSort = SongSort.titleAsc;
  PlaylistSort _playlistSort = PlaylistSort.titleAsc;
  SearchPlatform _platform = SearchPlatform.netease;
  String _query = '';

  /// 列表项错峰入场的窗口：窗口内构建的项逐项入场，850ms 后关闭，
  /// 之后滚动或刷新列表不再重播。
  bool _entranceActive = true;
  Timer? _entranceTimer;
  bool _onlineLoadAllScheduled = false;

  @override
  void initState() {
    super.initState();
    // 在线歌单使用平台页设置的默认平台；未关联时会在展示时回落到已连接平台。
    _platform = ref.read(settingsControllerProvider).defaultOnlinePlatform;
    _scrollController.addListener(_handleScroll);
    _startEntranceWindow();
  }

  @override
  void dispose() {
    _entranceTimer?.cancel();
    _scrollController.dispose();
    _searchController.dispose();
    _collapse.dispose();
    super.dispose();
  }

  /// 开启一轮入场窗口：切换分段、在线歌单返回时调用，
  /// 窗口内新构建的列表项会像收藏页一样错峰浮现。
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

  void _handleScroll() {
    if (!_scrollController.hasClients) {
      return;
    }
    _collapse.value = (_scrollController.offset / _collapseDistance).clamp(
      0.0,
      1.0,
    );
    if (_tab == LibraryTab.online && !_searching) {
      if (_scrollController.position.extentAfter < 900) {
        _loadMoreOnline();
      }
    }
  }

  bool get _searching => _query.trim().isNotEmpty;

  List<LibrarySong> _filterFavorites(List<LibrarySong> source) {
    final query = _query.trim().toLowerCase();
    final items = source.where((item) {
      if (query.isEmpty) {
        return true;
      }
      final song = item.song;
      return song.title.toLowerCase().contains(query) ||
          song.artist.toLowerCase().contains(query) ||
          song.album.toLowerCase().contains(query);
    }).toList();
    items.sort(_songSort.compare);
    return items;
  }

  List<LibraryPlaylist> _filterPlaylists(List<LibraryPlaylist> source) {
    final query = _query.trim().toLowerCase();
    final items = source.where((item) {
      if (query.isEmpty) {
        return true;
      }
      return item.title.toLowerCase().contains(query);
    }).toList();
    items.sort(_playlistSort.compare);
    return items;
  }

  List<OnlinePlaylist> _filterOnlinePlaylists(List<OnlinePlaylist> source) {
    final query = _query.trim().toLowerCase();
    if (query.isEmpty) {
      return source;
    }
    return source
        .where(
          (item) =>
              item.title.toLowerCase().contains(query) ||
              item.creator.toLowerCase().contains(query),
        )
        .toList();
  }

  /// 只在已登录的平台之间轮转，切换后重新请求该平台的歌单。
  void _switchPlatform() {
    final accounts = ref.read(accountsControllerProvider).accounts;
    final connected = connectedOnlinePlatforms(accounts);
    if (connected.length < 2) {
      return;
    }
    final current = resolveOnlinePlatform(_platform, accounts);
    final next = connected[(connected.indexOf(current) + 1) % connected.length];
    setState(() => _platform = next);
    ref.invalidate(onlineLibraryProvider(next));
    _startEntranceWindow();
  }

  /// 把 [index] 处的歌曲滚到固定顶栏下方的位置。
  void _scrollToSong(int index) {
    if (!_scrollController.hasClients) {
      return;
    }
    final header = _headerKey.currentContext?.findRenderObject();
    final headerExtent = header is RenderBox ? header.size.height : 0.0;
    final rowTop = _topBarHeight + 16 + headerExtent + index * _songExtent;
    final target = (rowTop - _topBarHeight - 12)
        .clamp(0.0, _scrollController.position.maxScrollExtent)
        .toDouble();
    _scrollController.animateTo(
      target,
      duration: const Duration(milliseconds: 460),
      curve: Curves.easeOutCubic,
    );
  }

  Future<void> _play(LibrarySong item, List<LibrarySong> items) async {
    if (items.isEmpty) {
      return;
    }
    final tracks = [
      for (final candidate in items)
        (platform: candidate.platform, song: candidate.song),
    ];
    final index = items.indexWhere(
      (candidate) =>
          candidate.platform == item.platform &&
          candidate.song.id == item.song.id,
    );
    final ok = await ref
        .read(playerControllerProvider.notifier)
        .playQueue(
          tracks: tracks,
          startIndex: index < 0 ? 0 : index,
          sourceName: '收藏',
        );
    if (ok || !mounted) {
      return;
    }
    final message = ref.read(playerControllerProvider).error ?? '获取播放地址失败';
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final bottomPadding =
        BottomChrome.contentInset + MediaQuery.paddingOf(context).bottom + 32;

    final favoritesSource = ref.watch(
      favoritesControllerProvider.select((state) => state.songs),
    );
    final playlistsSource = ref.watch(
      playlistsControllerProvider.select((state) => state.playlists),
    );
    final favoritesLoaded = ref.watch(
      favoritesControllerProvider.select((state) => state.loaded),
    );
    final playlistsLoaded = ref.watch(
      playlistsControllerProvider.select((state) => state.loaded),
    );

    final accounts = ref.watch(
      accountsControllerProvider.select((state) => state.accounts),
    );
    final connected = connectedOnlinePlatforms(accounts);
    final platform = resolveOnlinePlatform(_platform, accounts);
    ref.listen(accountsControllerProvider.select((state) => state.accounts), (
      previous,
      next,
    ) {
      final nextConnected = connectedOnlinePlatforms(next);
      if (nextConnected.isNotEmpty && !nextConnected.contains(_platform)) {
        setState(() => _platform = nextConnected.first);
      }
    });

    final onlineAsync = _tab == LibraryTab.online
        ? ref.watch(onlineLibraryProvider(platform))
        : null;
    // 在线歌单是异步返回的，数据到达时重开入场窗口，卡片才会逐项浮现。
    if (_tab == LibraryTab.online) {
      ref.listen<AsyncValue<OnlineLibrarySnapshot>>(
        onlineLibraryProvider(platform),
        (previous, next) {
          if (previous != null && !previous.hasValue && next.hasValue) {
            _startEntranceWindow();
          }
        },
      );
    }
    final onlineSnapshot = onlineAsync?.value;
    final online = _filterOnlinePlaylists(
      onlineSnapshot?.playlists ?? const [],
    );

    // 搜索时在线歌单只加载了前几页，进入搜索后自动补齐全部歌单。
    if (_tab == LibraryTab.online && _searching) {
      final snapshot = onlineSnapshot;
      if (snapshot != null &&
          snapshot.connected &&
          snapshot.hasMore &&
          !snapshot.loadingAll &&
          !snapshot.loadingMore &&
          snapshot.moreError == null) {
        _scheduleOnlineLoadAll();
      }
    }

    final favorites = _filterFavorites(favoritesSource);
    final playlists = _filterPlaylists(playlistsSource);
    final visibleCount = switch (_tab) {
      LibraryTab.favorites => favorites.length,
      LibraryTab.playlists => playlists.length,
      LibraryTab.online => online.length,
    };
    final String summary;
    if (_tab == LibraryTab.online) {
      final count = onlineSnapshot?.playlists.length;
      summary = count == null
          ? '${platform.label} · 在线歌单'
          : '${platform.label} · $count 个在线歌单';
    } else {
      summary = '${favoritesSource.length} 首收藏 · ${playlistsSource.length} 个歌单';
    }
    final found = '找到 $visibleCount ${_tab.countUnit}';

    final currentKey = ref.watch(
      playerControllerProvider.select(
        (state) => state.track == null
            ? null
            : '${state.platform?.name}:${state.track!.id}',
      ),
    );
    // 只有收藏分段展示歌曲行；正在播放的歌曲不在当前列表时隐藏定位按钮。
    final playingIndex = _tab == LibraryTab.favorites
        ? favorites.indexWhere(
            (item) => '${item.platform.name}:${item.song.id}' == currentKey,
          )
        : -1;

    return Scaffold(
      backgroundColor: scheme.surface,
      body: SafeArea(
        bottom: false,
        child: Stack(
          children: [
            CustomScrollView(
              controller: _scrollController,
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(
                    20,
                    _topBarHeight + 16,
                    20,
                    0,
                  ),
                  sliver: SliverToBoxAdapter(
                    child: Column(
                      key: _headerKey,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ValueListenableBuilder<double>(
                          valueListenable: _collapse,
                          builder: (context, value, child) => Opacity(
                            opacity: 1 - value,
                            child: Transform.translate(
                              offset: Offset(0, -16 * value),
                              child: Transform.scale(
                                scale: 1 - 0.18 * value,
                                alignment: Alignment.topLeft,
                                child: child,
                              ),
                            ),
                          ),
                          child: _Masthead(
                            summary: summary,
                            found: found,
                            searching: _searching,
                          ),
                        ),
                        const SizedBox(height: 20),
                        SegmentedTabs(
                          labels: [
                            for (final tab in LibraryTab.values) tab.label,
                          ],
                          selectedIndex: _tab.index,
                          onSelected: (index) {
                            final next = LibraryTab.values[index];
                            if (next == _tab) {
                              return;
                            }
                            setState(() => _tab = next);
                            _startEntranceWindow();
                          },
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: _SearchPill(
                                controller: _searchController,
                                hint: _tab.searchHint,
                                hasText: _query.isNotEmpty,
                                onChanged: (value) =>
                                    setState(() => _query = value),
                                onClear: () {
                                  _searchController.clear();
                                  setState(() => _query = '');
                                },
                                onSubmit: () =>
                                    FocusScope.of(context).unfocus(),
                              ),
                            ),
                            const SizedBox(width: 8),
                            _buildTrailingAction(platform),
                            if (_tab == LibraryTab.playlists) ...[
                              const SizedBox(width: 8),
                              _CreatePlaylistButton(
                                onTap: () =>
                                    context.push<void>('/playlists/new'),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 8),
                      ],
                    ),
                  ),
                ),
                ..._buildTabSlivers(
                  favorites,
                  playlists,
                  online,
                  onlineAsync,
                  currentKey,
                  platform,
                  connected,
                  favoritesLoading: !favoritesLoaded,
                  playlistsLoading: !playlistsLoaded,
                ),
                SliverToBoxAdapter(child: SizedBox(height: bottomPadding)),
              ],
            ),
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: ValueListenableBuilder<double>(
                valueListenable: _collapse,
                builder: (context, value, child) =>
                    _LibraryTopBar(collapse: value),
              ),
            ),
            Positioned(
              right: 16,
              bottom: bottomPadding - 16,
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
    );
  }

  /// 在线分段用平台切换取代排序；收藏与歌单仍保留排序菜单。
  Widget _buildTrailingAction(SearchPlatform platform) {
    if (_tab == LibraryTab.online) {
      return PlatformSwitchButton(
        label: platform.shortLabel,
        iconAsset: platform.brand.iconAsset,
        onTap: _switchPlatform,
        size: 44,
      );
    }
    return _buildSortButton();
  }

  Widget _buildSortButton() {
    final active = switch (_tab) {
      LibraryTab.favorites => _songSort != SongSort.titleAsc,
      LibraryTab.playlists => _playlistSort != PlaylistSort.titleAsc,
      LibraryTab.online => false,
    };

    return _SortMenuButton(active: active, options: _buildSortOptions());
  }

  List<_SortOption> _buildSortOptions() {
    return switch (_tab) {
      LibraryTab.favorites => [
        for (final sort in SongSort.values)
          (
            label: sort.label,
            icon: sort.icon,
            selected: sort == _songSort,
            onSelected: () => setState(() => _songSort = sort),
          ),
      ],
      LibraryTab.playlists => [
        for (final sort in PlaylistSort.values)
          (
            label: sort.label,
            icon: sort.icon,
            selected: sort == _playlistSort,
            onSelected: () => setState(() => _playlistSort = sort),
          ),
      ],
      LibraryTab.online => const [],
    };
  }

  List<Widget> _buildTabSlivers(
    List<LibrarySong> favorites,
    List<LibraryPlaylist> playlists,
    List<OnlinePlaylist> online,
    AsyncValue<OnlineLibrarySnapshot>? onlineAsync,
    String? currentKey,
    SearchPlatform platform,
    List<SearchPlatform> connected, {
    required bool favoritesLoading,
    required bool playlistsLoading,
  }) {
    switch (_tab) {
      case LibraryTab.favorites:
        if (favoritesLoading) {
          return [_skeletonSliver()];
        }
        if (favorites.isEmpty) {
          return [_emptySliver(_favoritesEmptyState())];
        }
        return [
          SliverList.builder(
            itemCount: favorites.length,
            itemBuilder: (context, index) {
              final item = favorites[index];
              return EntranceReveal(
                key: ValueKey('${item.platform.name}:${item.song.id}'),
                order: 3 + index,
                play: _entranceActive,
                child: SwipeActionRow(
                  onRemove: () => ref
                      .read(favoritesControllerProvider.notifier)
                      .remove(item),
                  child: LibrarySongRow(
                    item: item,
                    isPlaying:
                        '${item.platform.name}:${item.song.id}' == currentKey,
                    onTap: () => _play(item, favorites),
                  ),
                ),
              );
            },
          ),
        ];
      case LibraryTab.playlists:
        if (playlistsLoading) {
          return [_skeletonSliver()];
        }
        if (playlists.isEmpty) {
          return [_emptySliver(_playlistsEmptyState())];
        }
        return [
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            sliver: SliverGrid(
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                mainAxisSpacing: 12,
                crossAxisSpacing: 16,
                childAspectRatio: 0.78,
              ),
              delegate: SliverChildBuilderDelegate((context, index) {
                final item = playlists[index];
                return EntranceReveal(
                  order: 3 + index,
                  play: _entranceActive,
                  child: LibraryPlaylistCard(
                    title: item.title,
                    subtitle: '${item.songCount} 首 · ${item.sourceLabel}',
                    coverUrl: item.coverUrl,
                    coverPath: item.coverPath,
                    onTap: () => context.push<void>('/playlists/${item.id}'),
                  ),
                );
              }, childCount: playlists.length),
            ),
          ),
        ];
      case LibraryTab.online:
        final async = onlineAsync;
        if (async == null) {
          return const [];
        }
        if (async.isLoading && !async.hasValue) {
          return [_skeletonGridSliver()];
        }
        if (async.hasError) {
          return [
            _emptySliver(
              _onlineErrorState(
                async.error,
                platform,
                hasAnyAccount: connected.isNotEmpty,
              ),
            ),
          ];
        }
        final snapshot = async.value;
        if (snapshot == null || !snapshot.connected) {
          return [
            _emptySliver(
              _onlineDisconnectedState(
                platform,
                hasAnyAccount: connected.isNotEmpty,
              ),
            ),
          ];
        }
        if (online.isEmpty) {
          if (_searching && snapshot.hasMore) {
            return [
              _emptySliver(
                snapshot.moreError == null
                    ? _onlineSearchingState()
                    : _onlineErrorState(
                        snapshot.moreError,
                        platform,
                        hasAnyAccount: connected.isNotEmpty,
                      ),
              ),
            ];
          }
          return [_emptySliver(_onlineEmptyState(platform))];
        }
        return [
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            sliver: SliverGrid(
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                mainAxisSpacing: 12,
                crossAxisSpacing: 16,
                childAspectRatio: 0.78,
              ),
              delegate: SliverChildBuilderDelegate((context, index) {
                final item = online[index];
                return EntranceReveal(
                  key: ValueKey('${item.platform.name}:${item.id}'),
                  order: 3 + index,
                  play: _entranceActive,
                  child: LibraryPlaylistCard(
                    title: item.title,
                    subtitle: '${item.songCount} 首 · ${item.creator}',
                    coverUrl: item.coverUrl,
                    onTap: () => _openOnlinePlaylist(item),
                    onTapDown: () => _prefetchOnlinePlaylist(item),
                  ),
                );
              }, childCount: online.length),
            ),
          ),
          if (snapshot.hasMore ||
              snapshot.loadingMore ||
              snapshot.loadingAll ||
              snapshot.moreError != null)
            SliverToBoxAdapter(child: _onlinePaginationFooter(snapshot)),
        ];
    }
  }

  Widget _skeletonSliver() {
    return const SliverToBoxAdapter(child: LibrarySkeletonRows());
  }

  Widget _skeletonGridSliver() {
    return const SliverPadding(
      padding: EdgeInsets.symmetric(horizontal: 20),
      sliver: SliverToBoxAdapter(child: LibrarySkeletonGrid()),
    );
  }

  Widget _emptySliver(Widget child) {
    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      sliver: SliverToBoxAdapter(child: child),
    );
  }

  Widget _favoritesEmptyState() {
    if (_searching) {
      return const _EmptyState(title: '没有匹配的收藏', subtitle: '换个关键词试试。');
    }
    return _EmptyState(
      title: '还没有收藏',
      subtitle: '音乐库目前为空，先去搜索页找点音乐吧。',
      actionLabel: '去搜索',
      actionIcon: Icons.search_rounded,
      onAction: () => context.push<void>('/search'),
    );
  }

  Widget _playlistsEmptyState() {
    if (_searching) {
      return const _EmptyState(title: '没有匹配的歌单', subtitle: '换个关键词试试。');
    }
    return _EmptyState(
      title: '还没有歌单',
      subtitle: '创建或收藏的歌单会在这里展示。',
      actionLabel: '新建歌单',
      actionIcon: Icons.add_rounded,
      onAction: () => context.push<void>('/playlists/new'),
    );
  }

  void _openOnlinePlaylist(OnlinePlaylist playlist) {
    _prefetchOnlinePlaylist(playlist);
    context.push<void>(
      '/online-playlists/${playlist.platform.name}',
      extra: playlist,
    );
  }

  void _loadMoreOnline() {
    final accounts = ref.read(accountsControllerProvider).accounts;
    final platform = resolveOnlinePlatform(_platform, accounts);
    if (accounts[platform] == null) {
      return;
    }
    ref.read(onlineLibraryProvider(platform).notifier).loadMore();
  }

  void _loadAllOnline() {
    final accounts = ref.read(accountsControllerProvider).accounts;
    final platform = resolveOnlinePlatform(_platform, accounts);
    if (accounts[platform] == null) {
      return;
    }
    ref.read(onlineLibraryProvider(platform).notifier).loadAll();
  }

  void _scheduleOnlineLoadAll() {
    if (_onlineLoadAllScheduled) {
      return;
    }
    _onlineLoadAllScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _onlineLoadAllScheduled = false;
      if (mounted) {
        _loadAllOnline();
      }
    });
  }

  /// 按下歌单卡片时预取首屏；详情页会复用同一个 in-flight 请求。
  void _prefetchOnlinePlaylist(OnlinePlaylist playlist) {
    final account = ref
        .read(accountsControllerProvider)
        .accounts[playlist.platform];
    if (account == null) {
      return;
    }
    ref.read(onlineLibraryRepositoryProvider).prefetchTracks(account, playlist);
  }

  Widget _onlineDisconnectedState(
    SearchPlatform platform, {
    required bool hasAnyAccount,
  }) {
    return _EmptyState(
      title: hasAnyAccount ? '未连接${platform.label}账号' : '尚未关联音乐平台',
      subtitle: hasAnyAccount
          ? '切换平台只会显示已登录账号的歌单。'
          : '在设置中连接网易云、QQ 音乐或酷狗账号后，这里会显示该账号的全部歌单。',
      actionLabel: '去账号页',
      actionIcon: Icons.link_rounded,
      onAction: () => context.push<void>(SettingsCategory.accounts.path),
    );
  }

  Widget _onlineEmptyState(SearchPlatform platform) {
    if (_searching) {
      return const _EmptyState(title: '没有匹配的在线歌单', subtitle: '换个关键词试试。');
    }
    return _EmptyState(
      title: '还没有在线歌单',
      subtitle: '在${platform.label}创建或收藏歌单后，会显示在这里。',
      actionLabel: '刷新',
      actionIcon: Icons.refresh_rounded,
      onAction: () => ref.invalidate(onlineLibraryProvider(platform)),
    );
  }

  Widget _onlineSearchingState() {
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: 48),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          SizedBox(height: 12),
          Text('正在加载全部歌单…'),
        ],
      ),
    );
  }

  Widget _onlinePaginationFooter(OnlineLibrarySnapshot snapshot) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    if (snapshot.loadingAll) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(width: 10),
            Text(
              '正在加载全部歌单…',
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      );
    }

    if (snapshot.loadingMore) {
      return const Padding(
        padding: EdgeInsets.fromLTRB(20, 16, 20, 32),
        child: Center(
          child: SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    }

    if (snapshot.moreError != null) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        child: Center(
          child: TextButton(
            onPressed: _searching ? _loadAllOnline : _loadMoreOnline,
            child: const Text('加载失败，点击重试'),
          ),
        ),
      );
    }

    if (snapshot.hasMore) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        child: Center(
          child: TextButton(
            onPressed: _searching ? _loadAllOnline : _loadMoreOnline,
            child: Text(_searching ? '加载全部歌单' : '加载更多'),
          ),
        ),
      );
    }

    return const SizedBox.shrink();
  }

  Widget _onlineErrorState(
    Object? error,
    SearchPlatform platform, {
    required bool hasAnyAccount,
  }) {
    final expired = error is OnlinePlaylistException && error.sessionExpired;
    return _EmptyState(
      title: expired ? '${platform.label}登录已失效' : '在线歌单加载失败',
      subtitle: expired
          ? '请重新登录${platform.label}账号后再试。'
          : (hasAnyAccount ? '平台暂时无法返回歌单数据，请稍后重试。' : '请先在设置中关联音乐平台账号。'),
      actionLabel: expired ? '去账号页' : '重试',
      actionIcon: expired ? Icons.link_rounded : Icons.refresh_rounded,
      onAction: () {
        if (expired) {
          context.push<void>(SettingsCategory.accounts.path);
        } else {
          ref.invalidate(onlineLibraryProvider(platform));
        }
      },
    );
  }
}

/// 刊头：大标题 + 计数行，搜索时切成「找到 N …」。
class _Masthead extends StatelessWidget {
  const _Masthead({
    required this.summary,
    required this.found,
    required this.searching,
  });

  final String summary;
  final String found;
  final bool searching;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final text = searching ? found : summary;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '音乐库',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.displaySmall?.copyWith(
            fontWeight: FontWeight.w800,
            letterSpacing: -1,
            color: scheme.onSurface,
          ),
        ),
        const SizedBox(height: 6),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 220),
          transitionBuilder: (child, animation) => FadeTransition(
            opacity: animation,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0, 0.3),
                end: Offset.zero,
              ).animate(animation),
              child: child,
            ),
          ),
          child: Text(
            text,
            key: ValueKey(text),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }
}

/// 固定顶栏：随刊头收缩显形。
class _LibraryTopBar extends StatelessWidget {
  const _LibraryTopBar({required this.collapse});

  final double collapse;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final solid = collapse >= 0.999;

    return SizedBox(
      height: _LibraryPageState._topBarHeight,
      child: Stack(
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: ColoredBox(
                color: scheme.surface.withValues(alpha: collapse),
              ),
            ),
          ),
          if (solid)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Divider(
                height: 0.5,
                thickness: 0.5,
                color: scheme.outlineVariant.withValues(alpha: 0.6),
              ),
            ),
          Positioned.fill(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Opacity(
                  opacity: collapse,
                  child: Text(
                    '音乐库',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: scheme.onSurface,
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

/// 搜索胶囊：占位随分段淡切，有输入时浮出清除键。
class _SearchPill extends StatelessWidget {
  const _SearchPill({
    required this.controller,
    required this.hint,
    required this.hasText,
    required this.onChanged,
    required this.onClear,
    required this.onSubmit,
  });

  final TextEditingController controller;
  final String hint;
  final bool hasText;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;
  final VoidCallback onSubmit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return SizedBox(
      height: 44,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          children: [
            const SizedBox(width: 16),
            Icon(
              Icons.search_rounded,
              size: 20,
              color: scheme.onSurfaceVariant,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Stack(
                alignment: Alignment.centerLeft,
                children: [
                  if (!hasText)
                    IgnorePointer(
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 180),
                        child: Text(
                          hint,
                          key: ValueKey(hint),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: scheme.onSurfaceVariant.withValues(
                              alpha: 0.7,
                            ),
                          ),
                        ),
                      ),
                    ),
                  TextField(
                    controller: controller,
                    onChanged: onChanged,
                    onSubmitted: (_) => onSubmit(),
                    textInputAction: TextInputAction.search,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurface,
                    ),
                    cursorColor: scheme.primary,
                    decoration: const InputDecoration(
                      isDense: true,
                      border: InputBorder.none,
                      contentPadding: EdgeInsets.symmetric(vertical: 11),
                    ),
                  ),
                ],
              ),
            ),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 160),
              child: hasText
                  ? IconButton(
                      key: const ValueKey('clear'),
                      onPressed: onClear,
                      tooltip: '清空',
                      icon: const Icon(Icons.close_rounded, size: 18),
                      color: scheme.onSurfaceVariant,
                      padding: EdgeInsets.zero,
                      visualDensity: VisualDensity.compact,
                      constraints: const BoxConstraints.tightFor(
                        width: 40,
                        height: 40,
                      ),
                    )
                  : const SizedBox(
                      key: ValueKey('placeholder'),
                      width: 40,
                      height: 40,
                    ),
            ),
            const SizedBox(width: 4),
          ],
        ),
      ),
    );
  }
}

/// 排序按钮：非默认排序时图标转主题色。
class _SortButton extends StatelessWidget {
  const _SortButton({required this.active, required this.onTap});

  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Tooltip(
      message: '排序',
      child: SizedBox(
        width: 44,
        height: 44,
        child: Material(
          color: scheme.surfaceContainerHigh,
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            customBorder: const CircleBorder(),
            child: Center(
              child: TweenAnimationBuilder<Color?>(
                tween: ColorTween(
                  end: active ? scheme.primary : scheme.onSurfaceVariant,
                ),
                duration: const Duration(milliseconds: 200),
                builder: (context, color, child) =>
                    Icon(Icons.sort_rounded, size: 20, color: color),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

typedef _SortOption = ({
  String label,
  IconData icon,
  bool selected,
  VoidCallback onSelected,
});

/// 排序入口：点击后在按钮下方展开排序面板，带展开 / 收起动画。
class _SortMenuButton extends StatefulWidget {
  const _SortMenuButton({required this.active, required this.options});

  final bool active;
  final List<_SortOption> options;

  @override
  State<_SortMenuButton> createState() => _SortMenuButtonState();
}

class _SortMenuButtonState extends State<_SortMenuButton>
    with SingleTickerProviderStateMixin {
  final LayerLink _link = LayerLink();
  final OverlayPortalController _portal = OverlayPortalController();
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 240),
    reverseDuration: const Duration(milliseconds: 170),
  );

  bool _open = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _show() {
    if (_open) {
      return;
    }
    _open = true;
    _portal.show();
    _controller.forward(from: 0);
  }

  void _close() {
    if (!_open) {
      return;
    }
    _open = false;
    _controller.reverse().then((_) {
      // 收起过程中重新打开时不要隐藏新的面板。
      if (mounted && !_open) {
        _portal.hide();
      }
    });
  }

  void _toggle() => _open ? _close() : _show();

  /// 选项按索引错峰浮现；收起时后出现的选项先消失。
  double _optionProgress(int index, double progress) {
    final start = 0.08 + index * 0.05;
    final end = (start + 0.45).clamp(0.0, 0.8);
    if (progress <= start) {
      return 0;
    }
    if (progress >= end) {
      return 1;
    }
    return Curves.easeOutCubic.transform((progress - start) / (end - start));
  }

  @override
  Widget build(BuildContext context) {
    return CompositedTransformTarget(
      link: _link,
      child: OverlayPortal(
        controller: _portal,
        overlayChildBuilder: _buildOverlay,
        child: _SortButton(active: widget.active, onTap: _toggle),
      ),
    );
  }

  Widget _buildOverlay(BuildContext context) {
    return SizedBox.expand(
      child: Stack(
        children: [
          Positioned.fill(
            child: ModalBarrier(
              dismissible: true,
              onDismiss: _close,
              color: Colors.transparent,
              semanticsLabel: '关闭排序',
            ),
          ),
          CompositedTransformFollower(
            link: _link,
            showWhenUnlinked: false,
            targetAnchor: Alignment.bottomRight,
            followerAnchor: Alignment.topRight,
            offset: const Offset(0, 8),
            child: AnimatedBuilder(
              animation: _controller,
              builder: (context, child) => _buildPanel(context),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPanel(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final progress = _controller.value;
    final fade = Curves.easeOutCubic.transform(progress);
    final scale = 0.92 + 0.08 * Curves.easeOutCubic.transform(progress);

    return Opacity(
      opacity: fade,
      child: Transform.translate(
        offset: Offset(0, -8 * (1 - fade)),
        child: Transform.scale(
          scale: scale,
          alignment: Alignment.topRight,
          child: Material(
            color: scheme.surfaceContainer,
            elevation: 8,
            shadowColor: Colors.black.withValues(alpha: 0.22),
            borderRadius: BorderRadius.circular(18),
            clipBehavior: Clip.antiAlias,
            child: Container(
              width: 216,
              padding: const EdgeInsets.symmetric(vertical: 6),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: scheme.outlineVariant.withValues(alpha: 0.4),
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var index = 0; index < widget.options.length; index++)
                    _buildOption(
                      context,
                      widget.options[index],
                      _optionProgress(index, progress),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildOption(
    BuildContext context,
    _SortOption option,
    double progress,
  ) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final selected = option.selected;
    final foreground = selected ? scheme.primary : scheme.onSurfaceVariant;

    return Opacity(
      opacity: progress,
      child: Transform.translate(
        offset: Offset(0, 6 * (1 - progress)),
        child: Material(
          color: selected
              ? scheme.primary.withValues(alpha: 0.08)
              : Colors.transparent,
          child: InkWell(
            onTap: () {
              _close();
              option.onSelected();
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              child: Row(
                children: [
                  Icon(option.icon, size: 18, color: foreground),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      option.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelLarge?.copyWith(
                        fontWeight: selected
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: selected ? scheme.primary : scheme.onSurface,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  AnimatedOpacity(
                    opacity: selected ? 1 : 0,
                    duration: const Duration(milliseconds: 160),
                    curve: Curves.easeOutCubic,
                    child: Icon(
                      Icons.check_rounded,
                      size: 18,
                      color: scheme.primary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 新建歌单按钮：与排序按钮同款的圆形入口，仅歌单 tab 显示。
class _CreatePlaylistButton extends StatelessWidget {
  const _CreatePlaylistButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Tooltip(
      message: '新建歌单',
      child: SizedBox(
        width: 44,
        height: 44,
        child: Material(
          color: scheme.primaryContainer,
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            customBorder: const CircleBorder(),
            child: Center(
              child: Icon(
                Icons.add_rounded,
                size: 22,
                color: scheme.onPrimaryContainer,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 空态：浮动音符 + 文案，可选引导药丸。
class _EmptyState extends StatefulWidget {
  const _EmptyState({
    required this.title,
    required this.subtitle,
    this.actionLabel,
    this.actionIcon,
    this.onAction,
  });

  final String title;
  final String subtitle;
  final String? actionLabel;
  final IconData? actionIcon;
  final VoidCallback? onAction;

  @override
  State<_EmptyState> createState() => _EmptyStateState();
}

class _EmptyStateState extends State<_EmptyState>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2200),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.stop();
    } else if (!_controller.isAnimating) {
      _controller.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Padding(
      padding: const EdgeInsets.only(top: 48, bottom: 64),
      child: Column(
        children: [
          AnimatedBuilder(
            animation: _controller,
            builder: (context, child) {
              final phase = math.sin(_controller.value * 2 * math.pi);
              return Transform.translate(
                offset: Offset(0, phase * 5),
                child: Transform.rotate(angle: phase * 0.1, child: child),
              );
            },
            child: Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: scheme.primary.withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.music_note_rounded, color: scheme.primary),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            widget.title,
            textAlign: TextAlign.center,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w600,
              color: scheme.onSurface,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            widget.subtitle,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          if (widget.actionLabel != null && widget.onAction != null) ...[
            const SizedBox(height: 20),
            Material(
              color: scheme.primary,
              shape: const StadiumBorder(),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: widget.onAction,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 10,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        widget.actionIcon ?? Icons.search_rounded,
                        size: 18,
                        color: scheme.onPrimary,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        widget.actionLabel!,
                        style: theme.textTheme.labelLarge?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: scheme.onPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
