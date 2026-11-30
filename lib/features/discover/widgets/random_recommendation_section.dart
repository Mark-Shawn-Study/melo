import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/http_headers.dart';
import '../../../shared/widgets/cover_art.dart';
import '../../auth/melo_auth_controller.dart';
import '../../player/player_controller.dart';
import '../data/recommendation/pool_recommendation.dart';
import '../data/recommendation/pool_recommendation_repository.dart';
import '../random_recommendation_controller.dart';

/// 首页「随机推荐」：登录后从共享歌曲池随机取一首其他人推荐的歌。
///
/// 点击后进入「发现新歌」模式：没有播放队列，只允许下一首，
/// 下一首继续从歌曲池随机挑选且不重复。
class RandomRecommendationSection extends ConsumerWidget {
  const RandomRecommendationSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final auth = ref.watch(meloAuthControllerProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Text(
            '随机推荐',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: SizedBox(
            height: _RecommendationCard.height,
            child: _buildContent(context, ref, auth),
          ),
        ),
      ],
    );
  }

  Widget _buildContent(
    BuildContext context,
    WidgetRef ref,
    MeloAuthState auth,
  ) {
    if (auth.isRestoring) {
      return const _LoadingCard();
    }
    if (!auth.isSignedIn) {
      return _PoolPrompt(
        icon: Icons.lock_outline_rounded,
        message: '登录 Melo 账号，随机听听大家推荐的歌',
        actionLabel: '去登录',
        onTap: () => context.push<void>('/settings/account/auth'),
      );
    }

    final recommendation = ref.watch(randomRecommendationProvider);
    return recommendation.when(
      loading: () => const _LoadingCard(),
      error: (error, stackTrace) => _PoolPrompt(
        icon: Icons.cloud_off_rounded,
        message: '歌曲池加载失败，请稍后重试',
        actionLabel: '重试',
        onTap: () => ref.invalidate(randomRecommendationProvider),
      ),
      data: (item) {
        if (item == null) {
          return _PoolPrompt(
            icon: Icons.auto_awesome_rounded,
            message: '还没有其他人推荐的歌，去播放页推荐一首吧',
            actionLabel: '刷新',
            onTap: () => ref.invalidate(randomRecommendationProvider),
          );
        }
        return _RecommendationCard(
          recommendation: item,
          onTap: () => _play(context, ref, item),
        );
      },
    );
  }

  static Future<void> _play(
    BuildContext context,
    WidgetRef ref,
    PoolRecommendation recommendation,
  ) async {
    final ok = await ref
        .read(playerControllerProvider.notifier)
        .playDiscovery(
          seed: recommendation.track,
          fetchNext: (exclude) async {
            final next = await ref
                .read(poolRecommendationRepositoryProvider)
                .random(exclude: exclude);
            return next?.track;
          },
        );
    if (ok || !context.mounted) {
      return;
    }

    final message = ref.read(playerControllerProvider).error ?? '获取播放地址失败';
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }
}

/// 未登录、空池或加载失败时的提示卡片。
class _PoolPrompt extends StatelessWidget {
  const _PoolPrompt({
    required this.icon,
    required this.message,
    required this.actionLabel,
    required this.onTap,
  });

  final IconData icon;
  final String message;
  final String actionLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Material(
      color: scheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(_RecommendationCard.radius),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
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
              const SizedBox(width: 8),
              Text(
                actionLabel,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: scheme.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LoadingCard extends StatelessWidget {
  const _LoadingCard();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(_RecommendationCard.radius),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(width: 12),
          Text(
            '正在从歌曲池挑选…',
            style: Theme.of(context).textTheme.bodyMedium
                ?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

/// 单曲胶囊：沿用播客卡片的圆形封面、标题与副标题排版。
class _RecommendationCard extends StatelessWidget {
  const _RecommendationCard({
    required this.recommendation,
    required this.onTap,
  });

  static const height = 72.0;
  static const radius = 36.0;
  static const _coverSize = 48.0;

  final PoolRecommendation recommendation;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final song = recommendation.song;
    final secondary = scheme.onPrimaryContainer.withValues(alpha: 0.72);

    return Material(
      color: scheme.primaryContainer,
      borderRadius: BorderRadius.circular(radius),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: height,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              children: [
                _RecommendationCover(url: song.coverUrl),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        song.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall?.copyWith(
                          color: scheme.onPrimaryContainer,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${song.artist} · 来自 ${recommendation.authorLabel}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: secondary,
                        ),
                      ),
                    ],
                  ),
                ),
                if (song.duration.inSeconds > 0) ...[
                  const SizedBox(width: 8),
                  Text(
                    _durationLabel(song.duration),
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: secondary,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  static String _durationLabel(Duration duration) {
    final minutes = duration.inMinutes;
    final seconds = duration.inSeconds.remainder(60);
    return '$minutes:${seconds.toString().padLeft(2, '0')}';
  }
}

class _RecommendationCover extends StatelessWidget {
  const _RecommendationCover({required this.url});

  final String? url;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fallback = const SongCoverFallback();

    final coverUrl = url;

    return ClipOval(
      child: SizedBox(
        width: _RecommendationCard._coverSize,
        height: _RecommendationCard._coverSize,
        child: coverUrl == null || coverUrl.isEmpty
            ? fallback
            : CachedNetworkImage(
                imageUrl: coverUrl,
                httpHeaders: coverImageHeaders,
                fit: BoxFit.cover,
                memCacheWidth: 132,
                fadeInDuration: const Duration(milliseconds: 150),
                placeholder: (context, url) =>
                    ColoredBox(color: scheme.surfaceContainerHighest),
                errorWidget: (context, url, error) => fallback,
              ),
      ),
    );
  }
}
