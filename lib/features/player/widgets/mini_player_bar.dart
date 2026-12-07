import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/http_headers.dart';
import '../../../shared/m3e/wavy_circular_progress_indicator.dart';
import '../../library/favorites_controller.dart';
import '../../settings/settings_controller.dart';
import '../player_controller.dart';

/// 悬浮迷你播放器：展示当前歌曲与播放状态。
class MiniPlayerBar extends ConsumerWidget {
  const MiniPlayerBar({super.key});

  static const _coverSize = 40.0;
  static const _ringSize = 56.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final platform = ref.watch(
      playerControllerProvider.select((state) => state.platform),
    );
    final track = ref.watch(
      playerControllerProvider.select((state) => state.track),
    );
    final isLoading = ref.watch(
      playerControllerProvider.select((state) => state.isLoading),
    );
    final isPlaying = ref.watch(
      playerControllerProvider.select((state) => state.isPlaying),
    );
    final duration = ref.watch(
      playerControllerProvider.select(
        (state) => state.duration ?? state.track?.duration,
      ),
    );
    // 位置是高频广播，只有进度环消费，不参与整块迷你播放器的重建。
    final position = ref.watch(playerPositionProvider);
    final enabled = track != null && !isLoading;
    final coverRotationEnabled = ref.watch(
      settingsControllerProvider.select(
        (settings) => settings.miniPlayerCoverRotation,
      ),
    );
    final favoriteEnabled = ref.watch(
      settingsControllerProvider.select(
        (settings) => settings.miniPlayerFavoriteEnabled,
      ),
    );
    final isFavorite = ref.watch(
      favoritesControllerProvider.select(
        (state) =>
            platform != null &&
            track != null &&
            state.contains(platform, track.id),
      ),
    );

    return ClipRRect(
      borderRadius: BorderRadius.circular(36),
      child: Material(
        color: scheme.primaryContainer,
        child: InkWell(
          onTap: track == null ? null : () => context.push<void>('/player'),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                _CoverRing(
                  url: track?.coverUrl,
                  active: track != null,
                  position: position,
                  duration: duration,
                  animate: isPlaying,
                  rotate: coverRotationEnabled,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        track?.title ?? '还没有播放歌曲',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall?.copyWith(
                          color: scheme.onPrimaryContainer,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        track?.artist ?? '从搜索页选择一首歌开始',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onPrimaryContainer.withValues(
                            alpha: 0.72,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                if (favoriteEnabled && platform != null && track != null) ...[
                  _FavoriteButton(
                    favorited: isFavorite,
                    onPressed: () {
                      unawaited(
                        ref.read(favoritesControllerProvider.notifier).toggle((
                          platform: platform,
                          song: track,
                        )),
                      );
                    },
                  ),
                  const SizedBox(width: 4),
                ],
                _PlayButton(
                  loading: isLoading,
                  playing: isPlaying,
                  enabled: enabled,
                  onPressed: () =>
                      ref.read(playerControllerProvider.notifier).togglePlay(),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 封面 + M3E 环形波浪进度；无歌曲时仅显示封面占位。
class _CoverRing extends StatelessWidget {
  const _CoverRing({
    required this.url,
    required this.active,
    required this.position,
    required this.duration,
    required this.animate,
    required this.rotate,
  });

  final String? url;
  final bool active;
  final ValueListenable<Duration> position;
  final Duration? duration;
  final bool animate;
  final bool rotate;

  @override
  Widget build(BuildContext context) {
    final cover = _CoverRotation(
      rotating: rotate,
      playing: animate,
      child: _Cover(url: url),
    );
    final scheme = Theme.of(context).colorScheme;

    if (!active) {
      return SizedBox(
        width: MiniPlayerBar._ringSize,
        height: MiniPlayerBar._ringSize,
        child: Center(child: cover),
      );
    }

    final totalMs = duration?.inMilliseconds ?? 0;
    return ValueListenableBuilder<Duration>(
      valueListenable: position,
      child: cover,
      builder: (context, current, child) {
        final progress = totalMs > 0
            ? (current.inMilliseconds / totalMs).clamp(0.0, 1.0)
            : 0.0;
        return WavyCircularProgressIndicator(
          value: progress,
          size: MiniPlayerBar._ringSize,
          color: scheme.primary,
          trackColor: scheme.onPrimaryContainer.withValues(alpha: 0.18),
          animate: animate,
          child: child,
        );
      },
    );
  }
}

/// 让封面随播放状态旋转；暂停时停在当前角度，关闭时回到初始角度。
class _CoverRotation extends StatefulWidget {
  const _CoverRotation({
    required this.rotating,
    required this.playing,
    required this.child,
  });

  final bool rotating;
  final bool playing;
  final Widget child;

  @override
  State<_CoverRotation> createState() => _CoverRotationState();
}

class _CoverRotationState extends State<_CoverRotation>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 8),
  );

  @override
  void initState() {
    super.initState();
    if (widget.rotating && widget.playing) {
      _controller.repeat();
    }
  }

  @override
  void didUpdateWidget(covariant _CoverRotation oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.rotating) {
      _controller.stop();
      _controller.value = 0;
      return;
    }
    if (widget.playing) {
      if (!_controller.isAnimating) {
        _controller.repeat();
      }
    } else {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RotationTransition(turns: _controller, child: widget.child);
  }
}

class _Cover extends StatelessWidget {
  const _Cover({this.url});

  final String? url;

  @override
  Widget build(BuildContext context) {
    final imageUrl = url;
    if (imageUrl == null || imageUrl.isEmpty) {
      return const _EmptyCover();
    }

    return ClipOval(
      child: SizedBox(
        width: MiniPlayerBar._coverSize,
        height: MiniPlayerBar._coverSize,
        child: CachedNetworkImage(
          imageUrl: imageUrl,
          httpHeaders: coverImageHeaders,
          fit: BoxFit.cover,
          memCacheWidth: 132,
          fadeInDuration: const Duration(milliseconds: 150),
          placeholder: (context, _) => ColoredBox(
            color: Theme.of(context).colorScheme.surfaceContainerHigh,
          ),
          errorWidget: (context, _, _) => const _EmptyCover(),
        ),
      ),
    );
  }
}

/// 无歌曲或封面缺失时的灰色占位封面。
class _EmptyCover extends StatelessWidget {
  const _EmptyCover();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Container(
      width: MiniPlayerBar._coverSize,
      height: MiniPlayerBar._coverSize,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        shape: BoxShape.circle,
      ),
      child: Icon(
        Icons.music_note_rounded,
        size: 20,
        color: scheme.onSurfaceVariant,
      ),
    );
  }
}

/// 迷你播放器里的收藏按钮：图标随当前歌曲的收藏状态切换。
class _FavoriteButton extends StatelessWidget {
  const _FavoriteButton({required this.favorited, required this.onPressed});

  final bool favorited;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return IconButton(
      onPressed: onPressed,
      tooltip: favorited ? '取消收藏' : '收藏',
      style: IconButton.styleFrom(
        foregroundColor: favorited
            ? scheme.primary
            : scheme.onPrimaryContainer.withValues(alpha: 0.72),
        minimumSize: const Size(40, 40),
        fixedSize: const Size(40, 40),
        padding: EdgeInsets.zero,
      ),
      icon: Icon(
        favorited ? Icons.favorite_rounded : Icons.favorite_border_rounded,
        size: 22,
      ),
    );
  }
}

class _PlayButton extends StatelessWidget {
  const _PlayButton({
    required this.loading,
    required this.playing,
    required this.enabled,
    required this.onPressed,
  });

  final bool loading;
  final bool playing;
  final bool enabled;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return IconButton(
      onPressed: enabled ? onPressed : null,
      tooltip: playing ? '暂停' : '播放',
      style: IconButton.styleFrom(
        backgroundColor: enabled ? scheme.primary : scheme.surfaceContainerHigh,
        foregroundColor: enabled ? scheme.onPrimary : scheme.onSurfaceVariant,
        disabledBackgroundColor: scheme.surfaceContainerHigh,
        disabledForegroundColor: scheme.onSurfaceVariant,
        shape: const CircleBorder(),
        minimumSize: const Size(48, 48),
        fixedSize: const Size(48, 48),
        padding: EdgeInsets.zero,
      ),
      icon: loading
          ? SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: scheme.onSurfaceVariant,
              ),
            )
          : Icon(
              playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
              size: 26,
            ),
    );
  }
}
