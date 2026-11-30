import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/http_headers.dart';
import '../../../core/theme/cover_theme.dart';
import '../../../shared/widgets/cover_art.dart';
import '../data/listening_stats/listening_stats_models.dart';
import '../listening_stats_controller.dart';
import 'listening_charts.dart';

/// 首页「听歌数据」卡片。
///
/// 参考 PixelPlayer 的统计概览卡：顶部标题栏、大号总时长、两项关键指标、
/// 收听时长最长的曲目，以及当天的收听时段折线图。数据来自本地真实播放记录。
class ListeningStatsCard extends ConsumerWidget {
  const ListeningStatsCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final async = ref.watch(listeningStatsProvider);
    final stats = async.value;

    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(28),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            color: scheme.surfaceContainer,
            padding: const EdgeInsets.fromLTRB(20, 18, 16, 18),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '听歌数据',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _todayLabel(stats?.generatedAt ?? DateTime.now()),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                Tooltip(
                  message: '查看详细统计',
                  child: Material(
                    color: scheme.primaryContainer,
                    shape: const CircleBorder(),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => context.push<void>('/listening-stats'),
                      customBorder: const CircleBorder(),
                      child: SizedBox(
                        width: 40,
                        height: 40,
                        child: Icon(
                          Icons.arrow_forward_rounded,
                          size: 20,
                          color: scheme.onPrimaryContainer,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (stats == null)
            _StatsPlaceholder(
              loading: async.isLoading,
              onRetry: () => ref.invalidate(listeningStatsProvider),
            )
          else
            _StatsBody(stats: stats),
        ],
      ),
    );
  }

  static String _todayLabel(DateTime time) {
    return '今天 · ${time.month}月${time.day}日';
  }
}

class _StatsBody extends StatelessWidget {
  const _StatsBody({required this.stats});

  final ListeningStatsSnapshot stats;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final topTrack = stats.todayTopTrack;

    return Container(
      color: scheme.primary.withValues(alpha: 0.06),
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '今日收听时长',
            style: theme.textTheme.labelMedium?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 4),
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: '${stats.todayMinutes}',
                  style: theme.textTheme.headlineLarge?.copyWith(
                    color: scheme.primary,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.8,
                  ),
                ),
                TextSpan(
                  text: ' 分钟',
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
          if (stats.todayPlays == 0) ...[
            const SizedBox(height: 6),
            Text(
              '今天还没有播放记录',
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: _Metric(
                  label: '播放次数',
                  value: '${stats.todayPlays}',
                  unit: '次',
                ),
              ),
              const SizedBox(width: 20),
              Expanded(
                child: _Metric(
                  label: '新听歌曲',
                  value: '${stats.todayNewSongs}',
                  unit: '首',
                ),
              ),
            ],
          ),
          const SizedBox(height: 22),
          Text(
            '收听时长最长的曲目',
            style: theme.textTheme.labelMedium?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 10),
          if (topTrack == null)
            _EmptyTopTrack(
              message: stats.todayPlays == 0 ? '今天还没有听歌记录' : '还没有足够的收听时长',
            )
          else
            _TopTrackRow(track: topTrack),
          const SizedBox(height: 24),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '收听时段',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const Spacer(),
              Text(
                '单位：分钟',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ListeningTimelineChart(
            hourlyMinutes: stats.hourlyMinutes,
            currentHour: stats.generatedAt.hour,
          ),
        ],
      ),
    );
  }
}

/// 数据首次加载中或加载失败时的卡片主体。
class _StatsPlaceholder extends StatelessWidget {
  const _StatsPlaceholder({required this.loading, required this.onRetry});

  final bool loading;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Container(
      color: scheme.primary.withValues(alpha: 0.06),
      padding: const EdgeInsets.fromLTRB(20, 22, 16, 22),
      child: Row(
        children: [
          if (loading)
            SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: scheme.primary,
              ),
            )
          else
            Icon(
              Icons.cloud_off_rounded,
              size: 20,
              color: scheme.onSurfaceVariant,
            ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              loading ? '正在统计今天的收听记录…' : '收听数据加载失败',
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
          if (!loading) TextButton(onPressed: onRetry, child: const Text('重试')),
        ],
      ),
    );
  }
}

/// 把时长格式化为卡片内可直接阅读的文案。
String _formatDuration(Duration duration) {
  if (duration > Duration.zero && duration.inMinutes == 0) {
    return '<1 分钟';
  }
  final hours = duration.inHours;
  final minutes = duration.inMinutes.remainder(60);
  if (hours == 0) {
    return '$minutes 分钟';
  }
  if (minutes == 0) {
    return '$hours 小时';
  }
  return '$hours 小时 $minutes 分';
}

class _Metric extends StatelessWidget {
  const _Metric({required this.label, required this.value, required this.unit});

  final String label;
  final String value;
  final String unit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: theme.textTheme.bodySmall?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 4),
        Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: value,
                style: theme.textTheme.titleLarge?.copyWith(
                  color: scheme.primary,
                  fontWeight: FontWeight.w600,
                  letterSpacing: -0.3,
                ),
              ),
              TextSpan(
                text: ' $unit',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// 当天没有可统计的收听时长时的占位行。
class _EmptyTopTrack extends StatelessWidget {
  const _EmptyTopTrack({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Container(
      height: 72,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(22),
      ),
      child: Row(
        children: [
          Icon(
            Icons.headphones_rounded,
            size: 22,
            color: scheme.onSurfaceVariant,
          ),
          const SizedBox(width: 12),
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
        ],
      ),
    );
  }
}

/// 与音乐库收藏列表一致的歌曲行样式，并使用封面提取的主题色渲染容器。
class _TopTrackRow extends StatefulWidget {
  const _TopTrackRow({required this.track});

  final ListeningTopTrack track;

  @override
  State<_TopTrackRow> createState() => _TopTrackRowState();
}

class _TopTrackRowState extends State<_TopTrackRow> {
  late Future<CoverTheme> _coverTheme = _loadTheme();

  Future<CoverTheme> _loadTheme() {
    final url = widget.track.song.coverUrl;
    if (url == null || url.isEmpty) {
      return Future.value(CoverTheme.fallback);
    }
    return CoverTheme.load(url);
  }

  @override
  void didUpdateWidget(covariant _TopTrackRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.track.song.coverUrl != widget.track.song.coverUrl) {
      _coverTheme = _loadTheme();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final track = widget.track;
    final coverUrl = track.song.coverUrl ?? '';

    return FutureBuilder<CoverTheme>(
      future: _coverTheme,
      builder: (context, snapshot) {
        final coverTheme =
            snapshot.data ??
            CoverTheme.cached(track.song.coverUrl) ??
            CoverTheme.fallback;
        final coverScheme = coverTheme.schemeFor(theme.brightness);
        final foreground = coverScheme.onPrimaryContainer;

        Widget coverFallback() => const CoverArt(size: 42, radius: 10);

        return AnimatedContainer(
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOutCubic,
          height: 72,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: coverScheme.primaryContainer,
            borderRadius: BorderRadius.circular(22),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.04),
                blurRadius: 3,
                offset: const Offset(0, 1),
              ),
            ],
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Row(
              children: [
                const SizedBox(width: 4),
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: SizedBox(
                    width: 42,
                    height: 42,
                    child: coverUrl.isEmpty
                        ? coverFallback()
                        : CachedNetworkImage(
                            imageUrl: coverUrl,
                            httpHeaders: coverImageHeaders,
                            fit: BoxFit.cover,
                            memCacheWidth: 126,
                            fadeInDuration: const Duration(milliseconds: 150),
                            placeholder: (context, url) => coverFallback(),
                            errorWidget: (context, url, error) =>
                                coverFallback(),
                          ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        track.song.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyLarge?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: foreground,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        track.song.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: foreground.withValues(alpha: 0.78),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  _formatDuration(track.listened),
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: foreground,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(width: 12),
              ],
            ),
          ),
        );
      },
    );
  }
}
