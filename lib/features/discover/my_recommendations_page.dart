import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../shared/widgets/circle_icon_button.dart';
import '../../shared/widgets/page_header.dart';
import '../../shared/widgets/placeholder_view.dart';
import '../library/widgets/library_items.dart';
import '../library/widgets/swipe_action_row.dart';
import '../../core/errors/melo_exception.dart';
import '../player/player_controller.dart';
import 'data/recommendation/pool_recommendation.dart';
import 'data/recommendation/pool_recommendation_repository.dart';

/// 「我推的歌」：本账号推荐到共享歌曲池的歌曲，按推荐时间倒序展示。
///
/// 列表沿用音乐库「收藏」的歌曲行样式，行尾展示推荐时间；
/// 左滑可删除推荐，删除后其他用户将无法在「随机推荐」里听到这首歌。
class MyRecommendationsPage extends ConsumerStatefulWidget {
  const MyRecommendationsPage({super.key});

  @override
  ConsumerState<MyRecommendationsPage> createState() =>
      _MyRecommendationsPageState();
}

class _MyRecommendationsPageState extends ConsumerState<MyRecommendationsPage> {
  final List<PoolRecommendation> _items = [];
  String? _nextCursor;
  String? _loadError;
  String? _moreError;
  bool _loading = true;
  bool _loadingMore = false;

  /// 刷新会让在途的「加载更多」失效，避免旧页数据追加到新列表。
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload({bool showLoading = true}) async {
    final generation = ++_generation;
    if (showLoading) {
      setState(() {
        _loading = true;
        _loadError = null;
      });
    }
    try {
      final page = await ref.read(poolRecommendationRepositoryProvider).mine();
      if (!mounted || generation != _generation) {
        return;
      }
      setState(() {
        _items
          ..clear()
          ..addAll(page.items);
        _nextCursor = page.nextCursor;
        _loading = false;
        _loadingMore = false;
        _loadError = null;
        _moreError = null;
      });
    } catch (error) {
      if (!mounted || generation != _generation) {
        return;
      }
      final message = _messageOf(error, '推荐列表加载失败，请稍后重试');
      if (showLoading) {
        setState(() {
          _loading = false;
          _loadingMore = false;
          _loadError = message;
        });
      } else {
        setState(() => _loadingMore = false);
        _showTip(message);
      }
    }
  }

  Future<void> _loadMore() async {
    final cursor = _nextCursor;
    if (cursor == null || _loadingMore) {
      return;
    }
    final generation = _generation;
    setState(() {
      _loadingMore = true;
      _moreError = null;
    });
    try {
      final page = await ref
          .read(poolRecommendationRepositoryProvider)
          .mine(cursor: cursor);
      if (!mounted || generation != _generation) {
        return;
      }
      setState(() {
        final seen = {for (final item in _items) item.id};
        _items.addAll(page.items.where((item) => !seen.contains(item.id)));
        _nextCursor = page.nextCursor;
        _loadingMore = false;
      });
    } catch (error) {
      if (!mounted || generation != _generation) {
        return;
      }
      setState(() {
        _loadingMore = false;
        _moreError = _messageOf(error, '加载失败，请稍后重试');
      });
    }
  }

  /// 先乐观移除，服务端删除失败时再插回原位置。
  Future<void> _remove(PoolRecommendation item) async {
    final index = _items.indexOf(item);
    if (index < 0) {
      return;
    }
    setState(() => _items.removeAt(index));
    try {
      await ref.read(poolRecommendationRepositoryProvider).delete(item.id);
      if (mounted) {
        _showTip('已删除推荐');
      }
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() => _items.insert(index.clamp(0, _items.length), item));
      _showTip(_messageOf(error, '删除失败，请稍后重试'));
    }
  }

  Future<void> _play(PoolRecommendation item) async {
    final tracks = [for (final candidate in _items) candidate.track];
    final index = _items.indexWhere((candidate) => candidate.id == item.id);
    final ok = await ref
        .read(playerControllerProvider.notifier)
        .playQueue(
          tracks: tracks,
          startIndex: index < 0 ? 0 : index,
          sourceName: '我推的歌',
        );
    if (ok || !mounted) {
      return;
    }
    final message = ref.read(playerControllerProvider).error ?? '获取播放地址失败';
    _showTip(message);
  }

  void _showTip(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(text),
          duration: const Duration(seconds: 2),
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  static String _messageOf(Object error, String fallback) {
    if (error is MeloException && error.message.isNotEmpty) {
      return error.message;
    }
    return fallback;
  }

  @override
  Widget build(BuildContext context) {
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
              title: '我推的歌',
              leading: CircleIconButton(
                onPressed: () => context.pop(),
                tooltip: '返回',
                icon: Icons.arrow_back_rounded,
              ),
            ),
            Expanded(child: _buildContent(currentKey)),
          ],
        ),
      ),
    );
  }

  Widget _buildContent(String? currentKey) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_loadError != null) {
      return _LoadErrorState(message: _loadError!, onRetry: _reload);
    }
    if (_items.isEmpty) {
      return const PlaceholderView(
        icon: Icons.send_rounded,
        title: '还没有推荐过歌曲',
        description: '在播放页点击「推荐」，把喜欢的歌分享给其他 Melo 用户。',
      );
    }

    final bottomPadding = MediaQuery.paddingOf(context).bottom + 24;
    final hasFooter = _nextCursor != null || _loadingMore || _moreError != null;

    return RefreshIndicator(
      onRefresh: () => _reload(showLoading: false),
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(0, 4, 0, bottomPadding),
        itemCount: _items.length + (hasFooter ? 1 : 0),
        itemBuilder: (context, index) {
          if (index >= _items.length) {
            return _buildFooter();
          }
          final item = _items[index];
          return SwipeActionRow(
            key: ValueKey(item.id),
            onRemove: () => _remove(item),
            child: LibrarySongRow(
              item: (platform: item.platform, song: item.song),
              isPlaying: '${item.platform.name}:${item.song.id}' == currentKey,
              onTap: () => _play(item),
              trailing: _RecommendedAt(time: item.createdAt),
            ),
          );
        },
      ),
    );
  }

  Widget _buildFooter() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Center(
        child: _loadingMore
            ? const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : TextButton(
                onPressed: _loadMore,
                child: Text(_moreError ?? '加载更多'),
              ),
      ),
    );
  }
}

/// 推荐时间：近期用相对时间，超过 30 天展示日期。
class _RecommendedAt extends StatelessWidget {
  const _RecommendedAt({required this.time});

  final DateTime? time;

  @override
  Widget build(BuildContext context) {
    final value = time;
    if (value == null) {
      return const SizedBox.shrink();
    }
    final theme = Theme.of(context);
    return Text(
      _formatRecommendationTime(value),
      style: theme.textTheme.labelSmall?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
      ),
    );
  }

  static String _formatRecommendationTime(DateTime time) {
    final local = time.toLocal();
    final diff = DateTime.now().difference(local);
    if (diff.isNegative || diff.inMinutes < 1) {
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
    return '${local.year}/${local.month}/${local.day}';
  }
}

class _LoadErrorState extends StatelessWidget {
  const _LoadErrorState({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.cloud_off_rounded,
              size: 48,
              color: scheme.onSurfaceVariant,
            ),
            const SizedBox(height: 14),
            Text(
              message,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 16),
            FilledButton.tonal(onPressed: onRetry, child: const Text('重试')),
          ],
        ),
      ),
    );
  }
}
