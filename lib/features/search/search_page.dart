import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/network/http_headers.dart';
import '../../shared/widgets/circle_icon_button.dart';
import '../../shared/widgets/cover_art.dart';
import '../../shared/widgets/page_header.dart';
import '../../shared/widgets/platform_switch_button.dart';
import '../accounts/platform_brand.dart';
import '../player/player_controller.dart';
import '../settings/settings_controller.dart';
import 'data/search_models.dart';
import 'data/search_platform.dart';
import 'data/search_repository.dart';
import 'search_history_controller.dart';

class SearchPage extends ConsumerStatefulWidget {
  const SearchPage({super.key});

  @override
  ConsumerState<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends ConsumerState<SearchPage> {
  static const _pageSize = 30;

  final TextEditingController _queryController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  late final SearchRepository _repository;

  SearchPlatform _platform = SearchPlatform.netease;
  String _submittedQuery = '';
  final List<SearchSong> _songs = [];
  final List<HotKeyword> _hotKeywords = [];

  bool _searching = false;
  bool _loadingMore = false;
  bool _hasMore = false;
  int _page = 0;
  Object? _searchError;

  bool _hotLoading = true;
  Object? _hotError;

  final List<String> _suggestions = [];
  Timer? _suggestDebounce;
  int _suggestToken = 0;
  bool _suggestLoading = false;
  CancelToken? _searchCancel;
  CancelToken? _suggestCancel;

  /// 搜索历史的入场动画每次进入页面只播放一次。
  var _historyRevealPlayed = false;

  /// 热榜动画代次；只有切换榜单时才递增，避免普通重建重复播放。
  var _hotRevealEpoch = 0;
  var _hotRevealedEpoch = -1;

  int _searchToken = 0;
  int _hotToken = 0;

  @override
  void initState() {
    super.initState();
    _repository = ref.read(searchRepositoryProvider);
    // 从平台页设置的搜索默认平台开始，进入页面后仍可临时切换。
    _platform = ref.read(settingsControllerProvider).defaultSearchPlatform;
    // 先恢复会话，再监听输入变化，避免恢复文本时触发一次联想请求。
    _restoreSession();
    _queryController.addListener(_onQueryChanged);
    _scrollController.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadHot());
  }

  @override
  void dispose() {
    _saveSession();
    _suggestDebounce?.cancel();
    _searchCancel?.cancel();
    _suggestCancel?.cancel();
    _queryController
      ..removeListener(_onQueryChanged)
      ..dispose();
    _scrollController
      ..removeListener(_onScroll)
      ..dispose();
    super.dispose();
  }

  void _onQueryChanged() {
    final query = _queryController.text.trim();

    if (query.isEmpty) {
      _resetSuggestions();
      if (_submittedQuery.isNotEmpty) {
        _searchCancel?.cancel();
        _searchToken++;
        ref.read(_searchSessionProvider.notifier).clear();
        setState(() {
          _submittedQuery = '';
          _songs.clear();
          _searchError = null;
          _searching = false;
          _loadingMore = false;
          _hasMore = false;
          _page = 0;
        });
        if (_hotKeywords.isEmpty && !_hotLoading) {
          _loadHot();
        }
        return;
      }
      setState(() {});
      return;
    }

    if (query == _submittedQuery) {
      _resetSuggestions();
    } else {
      _scheduleSuggestions(query);
    }
    setState(() {});
  }

  void _resetSuggestions() {
    _suggestDebounce?.cancel();
    _suggestCancel?.cancel();
    _suggestCancel = null;
    _suggestToken++;
    _suggestions.clear();
    _suggestLoading = false;
  }

  void _scheduleSuggestions(String query) {
    _suggestDebounce?.cancel();
    _suggestCancel?.cancel();
    _suggestCancel = null;
    final token = ++_suggestToken;
    _suggestions.clear();
    _suggestLoading = false;
    _suggestDebounce = Timer(const Duration(milliseconds: 260), () {
      if (!mounted || token != _suggestToken) {
        return;
      }
      final cancel = CancelToken();
      _suggestCancel = cancel;
      unawaited(_loadSuggestions(query, token, cancel));
    });
  }

  Future<void> _loadSuggestions(
    String query,
    int token,
    CancelToken cancelToken,
  ) async {
    setState(() => _suggestLoading = true);
    try {
      final suggestions = await _repository
          .clientFor(_platform)
          .suggestions(query, cancelToken: cancelToken);
      if (!mounted || token != _suggestToken) {
        return;
      }
      setState(() {
        _suggestions
          ..clear()
          ..addAll(suggestions);
        _suggestLoading = false;
      });
    } on DioException catch (error) {
      if (CancelToken.isCancel(error)) {
        return;
      }
      if (!mounted || token != _suggestToken) {
        return;
      }
      setState(() {
        _suggestions.clear();
        _suggestLoading = false;
      });
    } catch (_) {
      if (!mounted || token != _suggestToken) {
        return;
      }
      setState(() {
        _suggestions.clear();
        _suggestLoading = false;
      });
    }
  }

  void _onScroll() {
    if (!_scrollController.hasClients) {
      return;
    }
    final position = _scrollController.position;
    if (position.extentAfter < 900) {
      _loadMore();
    }
  }

  void _goBack() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/discover');
    }
  }

  void _switchPlatform() {
    final next = _platform.next;
    final pendingQuery = _queryController.text.trim();
    final editing = pendingQuery.isNotEmpty && pendingQuery != _submittedQuery;
    _searchCancel?.cancel();
    _searchToken++;
    _hotToken++;
    _hotRevealEpoch++;
    _resetSuggestions();
    setState(() {
      _platform = next;
      _songs.clear();
      _hotKeywords.clear();
      _page = 0;
      _hasMore = false;
      _searching = false;
      _loadingMore = false;
      _searchError = null;
      _hotError = null;
      _hotLoading = true;
      // 正在输入时切换平台不覆盖输入框，也不再用旧关键词发起搜索。
      if (editing) {
        _submittedQuery = '';
      }
    });

    if (editing) {
      _loadHot();
      _scheduleSuggestions(pendingQuery);
      return;
    }
    if (_submittedQuery.isEmpty) {
      _loadHot();
    } else {
      _startSearch(_submittedQuery);
    }
  }

  Future<void> _loadHot() async {
    final token = ++_hotToken;
    final cached = await _repository.cachedHot(_platform);
    if (!mounted || token != _hotToken) {
      return;
    }

    if (cached != null) {
      // 先展示本地缓存，网络刷新在后台完成，不再让热榜区域整块等待。
      setState(() {
        _hotKeywords
          ..clear()
          ..addAll(cached);
        _hotError = null;
        _hotLoading = false;
      });
    } else {
      setState(() {
        _hotLoading = true;
        _hotError = null;
      });
    }

    try {
      final keywords = await _repository.refreshHot(_platform);
      if (!mounted || token != _hotToken) {
        return;
      }
      setState(() {
        _hotKeywords
          ..clear()
          ..addAll(keywords);
        _hotError = null;
        _hotLoading = false;
      });
    } catch (error) {
      if (!mounted || token != _hotToken) {
        return;
      }
      if (cached == null) {
        setState(() {
          _hotError = error;
          _hotLoading = false;
        });
      }
    }
  }

  Future<void> _startSearch(String rawQuery) async {
    final query = rawQuery.trim();
    if (query.isEmpty) {
      return;
    }

    ref.read(searchHistoryControllerProvider.notifier).record(query);

    _resetSuggestions();
    _searchCancel?.cancel();
    final cancel = CancelToken();
    _searchCancel = cancel;
    // 先同步提交值，避免改写输入框时又触发一次联想请求。
    _submittedQuery = query;

    if (_queryController.text != query) {
      _queryController.value = TextEditingValue(
        text: query,
        selection: TextSelection.collapsed(offset: query.length),
      );
    }
    FocusScope.of(context).unfocus();
    if (_scrollController.hasClients) {
      _scrollController.jumpTo(0);
    }

    setState(() {
      _submittedQuery = query;
      _songs.clear();
      _searchError = null;
      _searching = true;
      _loadingMore = false;
      _hasMore = false;
      _page = 0;
    });

    final token = ++_searchToken;
    try {
      final result = await _repository
          .clientFor(_platform)
          .search(query, page: 1, pageSize: _pageSize, cancelToken: cancel);
      if (!mounted || token != _searchToken) {
        return;
      }
      setState(() {
        _songs.addAll(result.songs);
        _hasMore = result.hasMore;
        _page = 1;
        _searching = false;
      });
    } on DioException catch (error) {
      if (CancelToken.isCancel(error)) {
        return;
      }
      if (!mounted || token != _searchToken) {
        return;
      }
      setState(() {
        _searchError = error;
        _searching = false;
      });
    } catch (error) {
      if (!mounted || token != _searchToken) {
        return;
      }
      setState(() {
        _searchError = error;
        _searching = false;
      });
    }
  }

  Future<void> _loadMore() async {
    if (!_hasMore || _searching || _loadingMore) {
      return;
    }

    final token = _searchToken;
    final cancel = _searchCancel ??= CancelToken();
    setState(() => _loadingMore = true);

    try {
      final result = await _repository
          .clientFor(_platform)
          .search(
            _submittedQuery,
            page: _page + 1,
            pageSize: _pageSize,
            cancelToken: cancel,
          );
      if (!mounted || token != _searchToken) {
        return;
      }
      final seenIds = _songs.map((song) => song.id).toSet();
      setState(() {
        _songs.addAll(result.songs.where((song) => seenIds.add(song.id)));
        _hasMore = result.songs.isEmpty ? false : result.hasMore;
        _page += 1;
        _loadingMore = false;
      });
    } catch (error) {
      if (error is DioException && CancelToken.isCancel(error)) {
        return;
      }
      if (!mounted || token != _searchToken) {
        return;
      }
      setState(() {
        _loadingMore = false;
        _hasMore = false;
      });
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('加载更多失败，请稍后重试')));
    }
  }

  void _clearQuery() {
    _resetSuggestions();
    _queryController.clear();
    FocusScope.of(context).unfocus();
  }

  /// 搜索会话只保留 10 分钟，避免下次进入时看到过旧的结果。
  static const _sessionTtl = Duration(minutes: 10);

  void _restoreSession() {
    final session = ref.read(_searchSessionProvider);
    if (session == null) {
      return;
    }
    if (DateTime.now().difference(session.savedAt) > _sessionTtl) {
      ref.read(_searchSessionProvider.notifier).clear();
      return;
    }

    _platform = session.platform;
    _submittedQuery = session.submittedQuery;
    _songs.addAll(session.songs);
    _page = session.page;
    _hasMore = session.hasMore;
    _queryController.text = session.query;
    _resetSuggestions();

    if (session.scrollOffset > 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_scrollController.hasClients) {
          return;
        }
        final max = _scrollController.position.maxScrollExtent;
        _scrollController.jumpTo(session.scrollOffset.clamp(0.0, max));
      });
    }
  }

  void _saveSession() {
    if (_submittedQuery.isEmpty || _songs.isEmpty) {
      return;
    }
    ref
        .read(_searchSessionProvider.notifier)
        .save(
          _SearchSession(
            platform: _platform,
            query: _queryController.text,
            submittedQuery: _submittedQuery,
            songs: List<SearchSong>.of(_songs),
            page: _page,
            hasMore: _hasMore,
            savedAt: DateTime.now(),
            scrollOffset: _scrollController.hasClients
                ? _scrollController.offset
                : 0,
          ),
        );
  }

  Future<void> _play(SearchSong song) async {
    final source = _submittedQuery.isEmpty ? '搜索' : '搜索「$_submittedQuery」';
    final ok = await ref
        .read(playerControllerProvider.notifier)
        .playQueue(
          tracks: [(platform: _platform, song: song)],
          sourceName: source,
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
    final historyKeywords = ref.watch(searchHistoryControllerProvider).keywords;
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(999),
      borderSide: BorderSide.none,
    );

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            PageHeader(
              title: '搜索',
              leading: CircleIconButton(
                onPressed: _goBack,
                tooltip: '返回',
                icon: Icons.arrow_back_rounded,
              ),
              action: PlatformSwitchButton(
                label: _platform.shortLabel,
                iconAsset: _platform.brand.iconAsset,
                onTap: _switchPlatform,
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 4, 14, 0),
              child: TextField(
                controller: _queryController,
                textInputAction: TextInputAction.search,
                onSubmitted: _startSearch,
                style: theme.textTheme.bodyMedium,
                decoration: InputDecoration(
                  hintText: '搜索歌曲、歌手、专辑',
                  hintStyle: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                  prefixIcon: Icon(
                    Icons.search_rounded,
                    size: 20,
                    color: scheme.onSurfaceVariant,
                  ),
                  suffixIcon: _queryController.text.isEmpty
                      ? null
                      : IconButton(
                          onPressed: _clearQuery,
                          tooltip: '清空',
                          icon: const Icon(Icons.close_rounded, size: 18),
                          visualDensity: VisualDensity.compact,
                        ),
                  filled: true,
                  fillColor: scheme.surfaceContainerHigh,
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(vertical: 14),
                  border: border,
                  enabledBorder: border,
                  focusedBorder: border,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Expanded(child: _buildContent(historyKeywords)),
          ],
        ),
      ),
    );
  }

  Widget _buildContent(List<String> historyKeywords) {
    final query = _queryController.text.trim();
    if (query.isNotEmpty && query != _submittedQuery) {
      return _buildSuggestions(query);
    }
    return _submittedQuery.isEmpty
        ? _buildHotSearches(historyKeywords)
        : _buildSearchResults();
  }

  Widget _buildSuggestions(String query) {
    final scheme = Theme.of(context).colorScheme;

    return ListView(
      padding: EdgeInsets.fromLTRB(
        14,
        8,
        14,
        MediaQuery.paddingOf(context).bottom + 32,
      ),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      children: [
        if (_suggestLoading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 24),
            child: Center(
              child: SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          )
        else if (_suggestions.isNotEmpty)
          Material(
            color: scheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(18),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (var index = 0; index < _suggestions.length; index++) ...[
                  if (index > 0)
                    Divider(
                      height: 1,
                      indent: 16,
                      endIndent: 16,
                      color: scheme.outlineVariant.withValues(alpha: 0.5),
                    ),
                  _SuggestionRow(
                    text: _suggestions[index],
                    query: query,
                    onTap: () =>
                        _startSearch(_suggestionKeyword(_suggestions[index])),
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }

  /// 联想词可能带「歌名 - 歌手」，提交时只用歌名部分。
  String _suggestionKeyword(String suggestion) {
    final index = suggestion.indexOf(' - ');
    return index > 0 ? suggestion.substring(0, index) : suggestion;
  }

  Widget _buildHotSearches(List<String> historyKeywords) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final animateHot =
        _hotKeywords.isNotEmpty &&
        !_hotLoading &&
        _hotRevealEpoch != _hotRevealedEpoch;
    if (animateHot) {
      final epoch = _hotRevealEpoch;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _hotRevealEpoch == epoch) {
          _hotRevealedEpoch = epoch;
        }
      });
    }

    return ListView(
      padding: EdgeInsets.fromLTRB(
        14,
        8,
        14,
        MediaQuery.paddingOf(context).bottom + 32,
      ),
      children: [
        if (historyKeywords.isNotEmpty) ...[
          _buildHistorySection(historyKeywords),
          const SizedBox(height: 24),
        ],
        Row(
          children: [
            Text(
              '${_platform.label}热搜榜',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const Spacer(),
            Text(
              '实时更新',
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (_hotKeywords.isEmpty && _hotLoading)
          const _StateView(
            child: SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          )
        else if (_hotKeywords.isEmpty && _hotError != null)
          _StateView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('热搜加载失败，请检查网络'),
                const SizedBox(height: 12),
                FilledButton.tonal(
                  onPressed: _loadHot,
                  child: const Text('重试'),
                ),
              ],
            ),
          )
        else
          _HotSearchBars(
            items: _hotKeywords,
            onTap: _startSearch,
            playKey: '${_platform.name}-$_hotRevealEpoch',
            animate: animateHot,
          ),
      ],
    );
  }

  Widget _buildHistorySection(List<String> keywords) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final animate = !_historyRevealPlayed;
    if (animate) {
      // 本帧创建的历史标签播放一次动画，之后即使重新出现也不再播放。
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _historyRevealPlayed = true;
        }
      });
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              '搜索历史',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const Spacer(),
            TextButton.icon(
              onPressed: _clearHistory,
              icon: const Icon(Icons.delete_outline_rounded, size: 16),
              label: const Text('清空'),
              style: TextButton.styleFrom(
                foregroundColor: scheme.onSurfaceVariant,
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                textStyle: theme.textTheme.labelMedium,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (var index = 0; index < keywords.length; index++)
              _StaggeredReveal(
                key: ValueKey('history-${keywords[index]}'),
                index: index,
                animate: animate,
                offset: const Offset(0, 0.25),
                child: _HistoryChip(
                  keyword: keywords[index],
                  onTap: () => _startSearch(keywords[index]),
                  onLongPress: () => ref
                      .read(searchHistoryControllerProvider.notifier)
                      .remove(keywords[index]),
                ),
              ),
          ],
        ),
      ],
    );
  }

  void _clearHistory() {
    ref.read(searchHistoryControllerProvider.notifier).clear();
  }

  Widget _buildSearchResults() {
    if (_searching) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_searchError != null) {
      return _StateView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.wifi_off_rounded,
              size: 40,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 12),
            const Text('搜索失败，请检查网络后重试'),
            const SizedBox(height: 12),
            FilledButton.tonal(
              onPressed: () => _startSearch(_submittedQuery),
              child: const Text('重试'),
            ),
          ],
        ),
      );
    }

    if (_songs.isEmpty) {
      return const _StateView(child: Text('没有找到相关歌曲'));
    }

    return ListView.builder(
      controller: _scrollController,
      padding: EdgeInsets.fromLTRB(
        14,
        8,
        14,
        MediaQuery.paddingOf(context).bottom + 32,
      ),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      itemCount: _songs.length + 1,
      itemBuilder: (context, index) {
        if (index == _songs.length) {
          return _buildListFooter();
        }
        final song = _songs[index];
        return _SongTile(song: song, onTap: () => _play(song));
      },
    );
  }

  Widget _buildListFooter() {
    final theme = Theme.of(context);

    if (_loadingMore) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 20),
        child: Center(
          child: SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    }
    if (!_hasMore) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 20),
        child: Center(
          child: Text(
            '没有更多了',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      );
    }
    return const SizedBox(height: 24);
  }
}

class _HistoryChip extends StatelessWidget {
  const _HistoryChip({
    required this.keyword,
    required this.onTap,
    required this.onLongPress,
  });

  final String keyword;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Tooltip(
      message: '长按移除',
      child: Material(
        color: scheme.surfaceContainerHigh,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          customBorder: const StadiumBorder(),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 220),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Text(
                keyword,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelLarge?.copyWith(
                  color: scheme.onSurface,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SuggestionRow extends StatelessWidget {
  const _SuggestionRow({
    required this.text,
    required this.query,
    required this.onTap,
  });

  final String text;
  final String query;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
        child: Row(
          children: [
            Icon(
              Icons.north_west_rounded,
              size: 18,
              color: scheme.onSurfaceVariant,
            ),
            const SizedBox(width: 12),
            Expanded(child: _buildText(theme, scheme)),
          ],
        ),
      ),
    );
  }

  Widget _buildText(ThemeData theme, ColorScheme scheme) {
    final style = theme.textTheme.bodyLarge;
    final index = query.isEmpty ? -1 : text.indexOf(query);
    if (index < 0) {
      return Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: style,
      );
    }
    return Text.rich(
      TextSpan(
        style: style,
        children: [
          TextSpan(text: text.substring(0, index)),
          TextSpan(
            text: text.substring(index, index + query.length),
            style: TextStyle(
              color: scheme.primary,
              fontWeight: FontWeight.w600,
            ),
          ),
          TextSpan(text: text.substring(index + query.length)),
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }
}

class _HotSearchBars extends StatelessWidget {
  const _HotSearchBars({
    required this.items,
    required this.onTap,
    required this.playKey,
    required this.animate,
  });

  final List<HotKeyword> items;
  final ValueChanged<String> onTap;

  /// 平台或动画代次变化时 key 会改变，让入场动画重新播放。
  final String playKey;
  final bool animate;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (var index = 0; index < items.length; index++) ...[
          if (index > 0) const SizedBox(height: 8),
          _StaggeredReveal(
            key: ValueKey('hot-$playKey-${items[index].keyword}'),
            index: index,
            animate: animate,
            offset: const Offset(-0.06, 0),
            child: _HotSearchBar(
              rank: index + 1,
              item: items[index],
              onTap: () => onTap(items[index].keyword),
            ),
          ),
        ],
      ],
    );
  }
}

class _HotSearchBar extends StatelessWidget {
  const _HotSearchBar({
    required this.rank,
    required this.item,
    required this.onTap,
  });

  final int rank;
  final HotKeyword item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isTop = rank <= 3;

    return Row(
      children: [
        SizedBox(
          width: 26,
          child: Text(
            '$rank',
            textAlign: TextAlign.right,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: isTop ? FontWeight.w800 : FontWeight.w600,
              color: isTop ? scheme.primary : scheme.onSurfaceVariant,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Flexible(
          child: Align(
            alignment: Alignment.centerLeft,
            child: Material(
              color: isTop
                  ? scheme.primaryContainer
                  : scheme.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(999),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: onTap,
                child: Container(
                  height: 46,
                  constraints: const BoxConstraints(minWidth: 88),
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  child: Center(
                    widthFactor: 1,
                    child: Text(
                      item.keyword,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        color: isTop
                            ? scheme.onPrimaryContainer
                            : scheme.onSurface,
                        fontWeight: isTop ? FontWeight.w700 : FontWeight.w500,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _StaggeredReveal extends StatefulWidget {
  const _StaggeredReveal({
    super.key,
    required this.index,
    required this.child,
    this.animate = true,
    this.offset = const Offset(0, 0.2),
  });

  final int index;
  final Widget child;
  final bool animate;
  final Offset offset;

  @override
  State<_StaggeredReveal> createState() => _StaggeredRevealState();
}

class _StaggeredRevealState extends State<_StaggeredReveal> {
  static const _step = Duration(milliseconds: 36);
  static const _duration = Duration(milliseconds: 300);

  Timer? _timer;
  var _visible = false;

  @override
  void initState() {
    super.initState();
    _visible = !widget.animate;
    if (widget.animate) {
      _play();
    }
  }

  @override
  void didUpdateWidget(covariant _StaggeredReveal oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 已经播放过的历史标签不会因为后续重建重新播放。
    if (widget.animate && oldWidget.index != widget.index) {
      _play();
    }
  }

  void _play() {
    _timer?.cancel();
    _visible = false;
    _timer = Timer(_step * widget.index, () {
      if (!mounted) {
        return;
      }
      setState(() => _visible = true);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedOpacity(
      opacity: _visible ? 1 : 0,
      duration: _duration,
      curve: Curves.easeOut,
      child: AnimatedSlide(
        offset: _visible ? Offset.zero : widget.offset,
        duration: _duration,
        curve: Curves.easeOutCubic,
        child: widget.child,
      ),
    );
  }
}

class _SongTile extends StatelessWidget {
  const _SongTile({required this.song, required this.onTap});

  final SearchSong song;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final subtitle = song.album.isEmpty
        ? song.artist
        : '${song.artist} · ${song.album}';

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 9),
        child: Row(
          children: [
            _SongCover(url: song.coverUrl),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    song.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            if (song.duration.inSeconds > 0) ...[
              const SizedBox(width: 12),
              Text(
                _formatDuration(song.duration),
                style: theme.textTheme.labelSmall?.copyWith(
                  color: scheme.onSurfaceVariant.withValues(alpha: 0.9),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  String _formatDuration(Duration duration) {
    final minutes = duration.inMinutes;
    final seconds = duration.inSeconds.remainder(60);
    return '$minutes:${seconds.toString().padLeft(2, '0')}';
  }
}

class _SongCover extends StatelessWidget {
  const _SongCover({required this.url});

  static const _size = 56.0;

  final String? url;

  @override
  Widget build(BuildContext context) {
    final fallback = const CoverArt(size: _size, radius: 14);

    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: SizedBox(
        width: _size,
        height: _size,
        child: url == null
            ? fallback
            : CachedNetworkImage(
                imageUrl: url!,
                httpHeaders: coverImageHeaders,
                fit: BoxFit.cover,
                memCacheWidth: 168,
                fadeInDuration: const Duration(milliseconds: 150),
                placeholder: (context, url) => Container(
                  color: Theme.of(context).colorScheme.surfaceContainerHigh,
                ),
                errorWidget: (context, url, error) => fallback,
              ),
      ),
    );
  }
}

class _StateView extends StatelessWidget {
  const _StateView({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 200,
      alignment: Alignment.center,
      padding: const EdgeInsets.all(20),
      child: child,
    );
  }
}

/// 一次搜索会话的快照，用于退出搜索页后再次进入时先恢复旧结果。
class _SearchSession {
  const _SearchSession({
    required this.platform,
    required this.query,
    required this.submittedQuery,
    required this.songs,
    required this.page,
    required this.hasMore,
    required this.savedAt,
    required this.scrollOffset,
  });

  final SearchPlatform platform;
  final String query;
  final String submittedQuery;
  final List<SearchSong> songs;
  final int page;
  final bool hasMore;
  final DateTime savedAt;
  final double scrollOffset;
}

class _SearchSessionController extends Notifier<_SearchSession?> {
  @override
  _SearchSession? build() => null;

  void save(_SearchSession session) => state = session;

  void clear() => state = null;
}

final _searchSessionProvider =
    NotifierProvider<_SearchSessionController, _SearchSession?>(
      _SearchSessionController.new,
    );
