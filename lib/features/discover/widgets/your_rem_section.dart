import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/http_headers.dart';
import '../../../core/theme/cover_theme.dart';
import '../../history/listening_history_controller.dart';
import '../../library/favorites_controller.dart';
import '../../library/playlists_controller.dart';
import '../../player/data/player_cover.dart';
import '../../player/player_controller.dart';
import '../daily_recommendation_controller.dart';
import '../data/recommendation/daily_recommendation_models.dart';
import '../data/rem_default_playlist_repository.dart';

/// 首页「你的 REM」栏目。
///
/// 每天从收听历史里打捞「曾经喜欢、最近没怎么听」的歌：以一张巨大的
/// 高清封面作为主角，右下角是取色于该封面的圆形播放按钮。
/// 点击封面会从第一首开始播放今天的推荐队列；当播放队列仍来自这一份推荐时，
/// 按钮会切换为暂停态，点击即可暂停或继续当前播放。跨天或推荐重新生成后，
/// 旧队列不再被视为本栏目正在播放。
class YourRemSection extends ConsumerWidget {
  const YourRemSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final history = ref.watch(listeningHistoryControllerProvider);
    final favorites = ref.watch(favoritesControllerProvider);
    final playlists = ref.watch(playlistsControllerProvider);
    final recommendation = ref.watch(dailyRecommendationProvider);
    final daily = recommendation.value;
    final tracks = daily?.tracks ?? const <RecommendedTrack>[];

    // 队列归属：只有当前播放队列仍来自这一份推荐时才显示暂停态。
    // 跨天或推荐重新生成后，旧队列的标识不同，不会再被误认为本栏目正在播放。
    final playingRem = ref.watch(
      playerControllerProvider.select(
        (state) =>
            state.isPlaying &&
            daily != null &&
            state.queueSourceId == daily.playbackSourceId,
      ),
    );

    final ready = history.loaded && favorites.loaded && playlists.loaded;
    if (!ready || (recommendation.isLoading && tracks.isEmpty)) {
      return const _RemStatus(loading: true);
    }
    if (tracks.isEmpty) {
      return _RemStatus(error: recommendation.hasError);
    }

    final isFallback = recommendation.value?.isFallback ?? false;
    // tracks 非空意味着 daily 一定存在。
    final sourceId = daily!.playbackSourceId;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _RemTitle(count: tracks.length),
              const Spacer(),
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: _RemOpenButton(
                  onTap: () => context.push<void>('/rem'),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        AspectRatio(
          aspectRatio: 1,
          child: _RemHeroCover(
            track: tracks.first,
            playing: playingRem,
            onTap: () => _play(context, ref, tracks, 0, sourceId),
            onPlayPressed: () => _toggleOrPlay(context, ref, tracks, sourceId),
          ),
        ),
        if (isFallback) ...[
          const SizedBox(height: 12),
          const RemFallbackNotice(),
        ],
      ],
    );
  }

  static Future<void> _play(
    BuildContext context,
    WidgetRef ref,
    List<RecommendedTrack> tracks,
    int index,
    String sourceId,
  ) async {
    final ok = await ref
        .read(playerControllerProvider.notifier)
        .playQueue(
          tracks: [
            for (final track in tracks)
              (platform: track.platform, song: track.song),
          ],
          startIndex: index,
          sourceName: '你的 REM',
          sourceId: sourceId,
        );
    if (ok || !context.mounted) {
      return;
    }

    final message = ref.read(playerControllerProvider).error ?? '获取播放地址失败';
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  /// 大图播放按钮：当前播放队列仍来自这一份推荐时，按钮负责暂停 / 继续；
  /// 其它情况（未播放、跨天后的旧队列或播放的是别的歌单）从第一首开始播放。
  static void _toggleOrPlay(
    BuildContext context,
    WidgetRef ref,
    List<RecommendedTrack> tracks,
    String sourceId,
  ) {
    final player = ref.read(playerControllerProvider);
    if (player.queueSourceId == sourceId) {
      unawaited(ref.read(playerControllerProvider.notifier).togglePlay());
      return;
    }
    unawaited(_play(context, ref, tracks, 0, sourceId));
  }
}

/// 还没有推荐结果时的占位：加载中、空历史或生成失败。
class _RemStatus extends StatelessWidget {
  const _RemStatus({this.loading = false, this.error = false});

  final bool loading;
  final bool error;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final label = loading ? '正在整理' : (error ? '暂时失联' : '等待回忆');
    final message = loading
        ? '正在从收听记录里打捞回忆…'
        : error
        ? '这次没能整理出回忆，下次进来再看看。'
        : '还没有足够的收听记录。多听几首，这里每天会为你打捞一段回忆。';

    return SizedBox(
      height: 236,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 22),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const _RemTitle(),
              const Spacer(),
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: _RemHint(label: label),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(24),
            ),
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
                    error ? Icons.cloud_off_rounded : Icons.nightlight_round,
                    size: 20,
                    color: scheme.onSurfaceVariant,
                  ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    message,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                      height: 1.5,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 使用默认歌单时的提示：说明当前内容并非按收听历史生成，
/// 避免用户误解「你的 REM」已经可用。
class RemFallbackNotice extends StatelessWidget {
  const RemFallbackNotice({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        remFallbackPlaylistDescription,
        style: theme.textTheme.bodySmall?.copyWith(
          color: scheme.onSurfaceVariant,
          height: 1.5,
        ),
      ),
    );
  }
}

class _RemTitle extends StatelessWidget {
  const _RemTitle({this.count});

  /// 推荐歌曲数；为 null 时（尚未生成）不显示数量。
  final int? count;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final count = this.count;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          count == null ? '你的' : '你的$count首',
          style: theme.textTheme.titleLarge?.copyWith(
            color: scheme.onSurfaceVariant,
            fontWeight: FontWeight.w600,
            letterSpacing: 6,
            height: 1.1,
          ),
        ),
        Text(
          'REM',
          style: theme.textTheme.displaySmall?.copyWith(
            fontSize: 44,
            color: scheme.onSurface,
            fontWeight: FontWeight.w900,
            letterSpacing: 1,
            height: 0.94,
          ),
        ),
      ],
    );
  }
}

class _RemHint extends StatelessWidget {
  const _RemHint({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: theme.textTheme.labelSmall?.copyWith(
          color: scheme.onSurfaceVariant,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

/// 栏目右上角的小箭头：进入当天的推荐歌单详情。
class _RemOpenButton extends StatelessWidget {
  const _RemOpenButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Tooltip(
      message: '查看歌单详情',
      child: Material(
        color: scheme.primaryContainer,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: SizedBox(
            width: 36,
            height: 36,
            child: Icon(
              Icons.arrow_forward_rounded,
              size: 18,
              color: scheme.onPrimaryContainer,
            ),
          ),
        ),
      ),
    );
  }
}

/// 巨大封面：主角是推荐队列的第一首，右下角挂一枚取色于该封面的圆形播放按钮。
class _RemHeroCover extends StatefulWidget {
  const _RemHeroCover({
    required this.track,
    required this.playing,
    required this.onTap,
    required this.onPlayPressed,
  });

  final RecommendedTrack track;

  /// 当前正在播放的歌曲是否属于这张歌单。
  final bool playing;

  final VoidCallback onTap;
  final VoidCallback onPlayPressed;

  @override
  State<_RemHeroCover> createState() => _RemHeroCoverState();
}

class _RemHeroCoverState extends State<_RemHeroCover> {
  late Future<CoverTheme> _theme;

  /// 列表里存的是平台缩略图，这里换成各平台可用的最大尺寸，避免放大发虚。
  String? get _coverUrl =>
      PlayerCover.highRes(widget.track.platform, widget.track.song.coverUrl);

  Future<CoverTheme> _loadTheme(String? url) {
    if (url == null || url.isEmpty) {
      return Future.value(CoverTheme.fallback);
    }
    return CoverTheme.load(url);
  }

  @override
  void initState() {
    super.initState();
    _theme = _loadTheme(_coverUrl);
  }

  @override
  void didUpdateWidget(covariant _RemHeroCover oldWidget) {
    super.didUpdateWidget(oldWidget);
    final previous = PlayerCover.highRes(
      oldWidget.track.platform,
      oldWidget.track.song.coverUrl,
    );
    if (previous != _coverUrl) {
      _theme = _loadTheme(_coverUrl);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final track = widget.track;
    final url = _coverUrl;

    return Semantics(
      button: true,
      label: '${track.song.title} · ${track.song.artist} · ${track.reason}',
      child: Tooltip(
        message: track.reason,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final side = constraints.biggest.shortestSide;
            // 巨大封面上的占位图标按尺寸放大，避免沿用列表小图标的观感。
            Widget coverFallback() => ColoredBox(
              color: scheme.primaryContainer,
              child: Center(
                child: Icon(
                  Icons.music_note_rounded,
                  size: side * 0.24,
                  color: scheme.onPrimaryContainer,
                ),
              ),
            );

            final image = url == null || url.isEmpty
                ? coverFallback()
                : CachedNetworkImage(
                    imageUrl: url,
                    httpHeaders: coverImageHeaders,
                    fit: BoxFit.cover,
                    memCacheWidth:
                        (side * MediaQuery.devicePixelRatioOf(context))
                            .round()
                            .clamp(240, 1440),
                    fadeInDuration: const Duration(milliseconds: 220),
                    placeholder: (context, url) => coverFallback(),
                    errorWidget: (context, url, error) => coverFallback(),
                  );

            return ClipRRect(
              borderRadius: BorderRadius.circular(30),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  GestureDetector(
                    onTap: widget.onTap,
                    behavior: HitTestBehavior.opaque,
                    child: image,
                  ),
                  Positioned(
                    right: 16,
                    bottom: 16,
                    child: FutureBuilder<CoverTheme>(
                      future: _theme,
                      builder: (context, snapshot) {
                        final coverTheme =
                            snapshot.data ??
                            CoverTheme.cached(url) ??
                            CoverTheme.fallback;
                        return _CoverPlayButton(
                          scheme: coverTheme.schemeFor(theme.brightness),
                          ringColor: scheme.surface,
                          size: (side * 0.16).clamp(56.0, 78.0).toDouble(),
                          playing: widget.playing,
                          onPressed: widget.onPlayPressed,
                        );
                      },
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

/// 圆形播放按钮，底色来自封面提取出的主题色。
///
/// [playing] 为 true 时展示暂停图标，表示当前正在播放这张歌单。
class _CoverPlayButton extends StatelessWidget {
  const _CoverPlayButton({
    required this.scheme,
    required this.ringColor,
    required this.size,
    required this.playing,
    this.onPressed,
  });

  final ColorScheme scheme;
  final Color ringColor;
  final double size;
  final bool playing;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: playing ? '暂停播放' : '播放回忆',
      child: DecoratedBox(
        decoration: BoxDecoration(color: ringColor, shape: BoxShape.circle),
        child: Padding(
          padding: const EdgeInsets.all(3),
          child: Material(
            color: scheme.primary,
            shape: const CircleBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onPressed,
              customBorder: const CircleBorder(),
              child: SizedBox(
                width: size,
                height: size,
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 180),
                  transitionBuilder: (child, animation) =>
                      FadeTransition(opacity: animation, child: child),
                  child: Icon(
                    playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                    key: ValueKey(playing),
                    size: size * 0.58,
                    color: scheme.onPrimary,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
