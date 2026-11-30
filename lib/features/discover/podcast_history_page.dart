import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../shared/widgets/circle_icon_button.dart';
import '../../shared/widgets/page_header.dart';
import '../player/player_controller.dart';
import 'data/podcast_repository.dart';
import 'widgets/podcast_episode_card.dart';

/// 播客历史：按日期列出往期每日播客。
class PodcastHistoryPage extends ConsumerStatefulWidget {
  const PodcastHistoryPage({super.key});

  @override
  ConsumerState<PodcastHistoryPage> createState() => _PodcastHistoryPageState();
}

class _PodcastHistoryPageState extends ConsumerState<PodcastHistoryPage> {
  final _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      ref.read(podcastHistoryControllerProvider.notifier).ensureLoaded();
    });
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients) {
      return;
    }
    if (_scrollController.position.extentAfter > 600) {
      return;
    }
    ref.read(podcastHistoryControllerProvider.notifier).loadMore();
  }

  Future<void> _play(int index) async {
    final items = ref.read(podcastHistoryControllerProvider).items;
    if (index < 0 || index >= items.length) {
      return;
    }
    final ok = await ref
        .read(playerControllerProvider.notifier)
        .playQueue(
          tracks: [for (final episode in items) episode.toQueueTrack()],
          startIndex: index,
          sourceName: '播客历史',
        );
    if (!ok && mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              ref.read(playerControllerProvider).error ?? '播放失败，请稍后重试',
            ),
            behavior: SnackBarBehavior.floating,
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final state = ref.watch(podcastHistoryControllerProvider);
    final bottomPadding = MediaQuery.paddingOf(context).bottom + 24;

    return Scaffold(
      backgroundColor: scheme.surface,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            PageHeader(
              title: '播客历史',
              leading: CircleIconButton(
                onPressed: () => context.pop(),
                tooltip: '返回',
                icon: Icons.arrow_back_rounded,
              ),
            ),
            Expanded(
              child: _buildBody(context, state, bottomPadding: bottomPadding),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(
    BuildContext context,
    PodcastHistoryState state, {
    required double bottomPadding,
  }) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    if (state.items.isEmpty) {
      if (state.loading || !state.loaded) {
        return const Center(child: CircularProgressIndicator());
      }
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                state.error == null
                    ? Icons.mic_none_rounded
                    : Icons.cloud_off_rounded,
                size: 36,
                color: scheme.onSurfaceVariant,
              ),
              const SizedBox(height: 12),
              Text(
                state.error ?? '还没有播客',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              if (state.error != null) ...[
                const SizedBox(height: 12),
                FilledButton.tonal(
                  onPressed: () => ref
                      .read(podcastHistoryControllerProvider.notifier)
                      .refresh(),
                  child: const Text('重新加载'),
                ),
              ],
            ],
          ),
        ),
      );
    }

    final showFooter =
        state.loadingMore || state.hasMore || state.error != null;

    return RefreshIndicator(
      onRefresh: () =>
          ref.read(podcastHistoryControllerProvider.notifier).refresh(),
      child: ListView.separated(
        controller: _scrollController,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(14, 4, 14, bottomPadding),
        itemCount: state.items.length + (showFooter ? 1 : 0),
        separatorBuilder: (context, index) => const SizedBox(height: 10),
        itemBuilder: (context, index) {
          if (index >= state.items.length) {
            return _buildFooter(state);
          }
          final episode = state.items[index];
          final subtitle = episode.host.isEmpty
              ? episode.dateLabel
              : '${episode.dateLabel} · ${episode.host}';
          return PodcastEpisodeCard(
            episode: episode,
            subtitle: subtitle,
            played: false,
            onTap: () => _play(index),
          );
        },
      ),
    );
  }

  Widget _buildFooter(PodcastHistoryState state) {
    if (state.loadingMore) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 16),
        child: Center(
          child: SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    }
    if (state.error != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Center(
          child: TextButton(
            onPressed: () =>
                ref.read(podcastHistoryControllerProvider.notifier).loadMore(),
            child: const Text('加载失败，点击重试'),
          ),
        ),
      );
    }
    return const SizedBox(height: 24);
  }
}
