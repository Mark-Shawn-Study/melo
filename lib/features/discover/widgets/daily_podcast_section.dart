import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../player/player_controller.dart';
import '../data/podcast_models.dart';
import '../data/podcast_repository.dart';
import 'podcast_episode_card.dart';

/// 首页「每日播客」：标题下方只有一行，左侧是节目胶囊，右侧是历史入口。
class DailyPodcastSection extends ConsumerWidget {
  const DailyPodcastSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final today = ref.watch(todayPodcastProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Text(
            '每日播客',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: SizedBox(
            height: PodcastEpisodeCard.height,
            child: Row(
              children: [
                Expanded(child: _buildEpisode(context, ref, today)),
                const SizedBox(width: 10),
                _PodcastHistoryButton(
                  onTap: () => context.push<void>('/podcast-history'),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildEpisode(
    BuildContext context,
    WidgetRef ref,
    AsyncValue<PodcastEpisode?> today,
  ) {
    return today.when(
      loading: () => const _PodcastPrompt(
        icon: Icons.hourglass_top_rounded,
        message: '正在准备今天的播客…',
        loading: true,
      ),
      error: (error, stackTrace) => _PodcastPrompt(
        icon: Icons.cloud_off_rounded,
        message: '播客加载失败，点击重试',
        actionLabel: '重试',
        onTap: () => ref.invalidate(todayPodcastProvider),
      ),
      data: (episode) {
        if (episode == null) {
          return _PodcastPrompt(
            icon: Icons.mic_none_rounded,
            message: '今天还没有播客',
            actionLabel: '刷新',
            onTap: () => ref.invalidate(todayPodcastProvider),
          );
        }
        return PodcastEpisodeCard(
          episode: episode,
          subtitle: episode.host.isEmpty ? null : episode.host,
          onTap: () => _play(context, ref, episode),
        );
      },
    );
  }

  Future<void> _play(
    BuildContext context,
    WidgetRef ref,
    PodcastEpisode episode,
  ) async {
    if (episode.audioUrl.isEmpty) {
      _showTip(context, '该节目暂无音频');
      return;
    }
    final ok = await ref
        .read(playerControllerProvider.notifier)
        .playQueue(tracks: [episode.toQueueTrack()], sourceName: '每日播客');
    if (!ok && context.mounted) {
      _showTip(
        context,
        ref.read(playerControllerProvider).error ?? '播放失败，请稍后重试',
      );
    }
  }
}

void _showTip(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ),
    );
}

/// 加载中、今日无播客或加载失败时的占位胶囊。
class _PodcastPrompt extends StatelessWidget {
  const _PodcastPrompt({
    required this.icon,
    required this.message,
    this.actionLabel,
    this.onTap,
    this.loading = false,
  });

  final IconData icon;
  final String message;
  final String? actionLabel;
  final VoidCallback? onTap;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final actionLabel = this.actionLabel;

    return Material(
      color: scheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(PodcastEpisodeCard.height / 2),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              if (loading)
                SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: scheme.onSurfaceVariant,
                  ),
                )
              else
                Icon(icon, size: 20, color: scheme.onSurfaceVariant),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  message,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
              if (actionLabel != null) ...[
                const SizedBox(width: 8),
                Text(
                  actionLabel,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: scheme.primary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// 圆形历史入口，仅含图标。
class _PodcastHistoryButton extends StatelessWidget {
  const _PodcastHistoryButton({required this.onTap});

  static const _size = 56.0;

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Center(
      child: Tooltip(
        message: '播客历史',
        child: Material(
          color: scheme.surfaceContainerHigh,
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            customBorder: const CircleBorder(),
            child: SizedBox(
              width: _size,
              height: _size,
              child: Icon(
                Icons.history_rounded,
                size: 22,
                color: scheme.secondary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
