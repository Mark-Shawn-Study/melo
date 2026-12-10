import 'dart:async';
import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/network/http_headers.dart';
import '../../shared/haptics/app_haptics.dart';
import '../../shared/widgets/cover_art.dart';
import '../discover/recommendation_status_controller.dart';
import '../discover/widgets/recommend_to_pool_sheet.dart';
import '../library/favorites_controller.dart';
import '../library/widgets/playlist_picker_sheet.dart';
import '../search/data/search_platform.dart';
import '../settings/settings_controller.dart';
import 'data/player_cover.dart';
import 'player_controller.dart';
import 'widgets/playback_quality_sheet.dart';
import 'widgets/player_queue_sheet.dart';
import 'widgets/wave_progress_slider.dart';

/// 播放页：样式对齐 PixelPlayer 默认状态的播放界面。
class PlayerPage extends ConsumerStatefulWidget {
  const PlayerPage({super.key});

  @override
  ConsumerState<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends ConsumerState<PlayerPage> {
  bool _queueOpen = false;
  final ValueNotifier<double> _queueProgress = ValueNotifier<double>(0);

  @override
  void dispose() {
    _queueProgress.dispose();
    super.dispose();
  }

  void _openQueue() {
    if (_queueOpen) {
      return;
    }
    // 点击即反馈，不等抽屉的弹簧动画结束。
    AppHaptics.lightImpact();
    setState(() => _queueOpen = true);
  }

  void _closeQueue() {
    if (!_queueOpen) {
      return;
    }
    setState(() => _queueOpen = false);
  }

  @override
  Widget build(BuildContext context) {
    final track = ref.watch(
      playerControllerProvider.select((state) => state.track),
    );

    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
        statusBarBrightness: isDark ? Brightness.dark : Brightness.light,
        systemNavigationBarColor: scheme.primaryContainer,
        systemNavigationBarIconBrightness: isDark
            ? Brightness.light
            : Brightness.dark,
      ),
      child: PopScope(
        canPop: !_queueOpen,
        onPopInvokedWithResult: (didPop, result) {
          if (!didPop && _queueOpen) {
            _closeQueue();
          }
        },
        child: Scaffold(
          backgroundColor: scheme.primaryContainer,
          body: track == null
              ? _EmptyPlayer(onClose: () => Navigator.of(context).maybePop())
              : Stack(
                  fit: StackFit.expand,
                  children: [
                    Positioned.fill(
                      child: ValueListenableBuilder<double>(
                        valueListenable: _queueProgress,
                        child: SafeArea(
                          child: Column(
                            children: [
                              _PlayerTopBar(
                                onCollapse: () =>
                                    Navigator.of(context).maybePop(),
                                onShowParty: () => _showPartySheet(context),
                                onShowQueue: _openQueue,
                              ),
                              Expanded(
                                child: LayoutBuilder(
                                  builder: (context, constraints) {
                                    // 竖屏正常铺满；横屏或极矮屏幕改为可滚动，避免溢出。
                                    if (constraints.maxHeight >= 460) {
                                      return const _PlayerContent();
                                    }
                                    return const SingleChildScrollView(
                                      child: SizedBox(
                                        height: 460,
                                        child: _PlayerContent(),
                                      ),
                                    );
                                  },
                                ),
                              ),
                            ],
                          ),
                        ),
                        builder: (context, progress, child) {
                          return Transform.scale(
                            scale: 1 - 0.03 * progress,
                            child: child,
                          );
                        },
                      ),
                    ),
                    PlayerQueueSheet(
                      open: _queueOpen,
                      progress: _queueProgress,
                      onRequestClose: _closeQueue,
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

class _PlayerContent extends StatelessWidget {
  const _PlayerContent();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(
        children: const [
          SizedBox(height: 8),
          Expanded(child: Center(child: _PlayerCover())),
          _SongMetadata(),
          SizedBox(height: 4),
          _ProgressSection(),
          SizedBox(height: 12),
          _PlaybackControls(),
          SizedBox(height: 8),
        ],
      ),
    );
  }
}

void _showTip(BuildContext context, String message) {
  final messenger = ScaffoldMessenger.of(context);
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        duration: const Duration(seconds: 2),
        behavior: SnackBarBehavior.floating,
      ),
    );
}

/// 推荐抽屉打开流程中的重入保护：状态查询与抽屉动画期间忽略重复点击。
bool _recommendSheetBusy = false;

/// 把当前播放的歌曲推荐到共享歌曲池。
Future<void> _showRecommendSheet(BuildContext context, WidgetRef ref) async {
  if (_recommendSheetBusy) {
    return;
  }
  _recommendSheetBusy = true;
  try {
    final player = ref.read(playerControllerProvider);
    final platform = player.platform;
    final song = player.track;
    if (platform == null || song == null) {
      return;
    }
    // 播客不是平台歌曲，不进入共享歌曲池。
    if (platform == SearchPlatform.podcast) {
      return;
    }

    // 状态通常在播放页展示期间已预取；首次打开或预取失败时等待一次，
    // 让抽屉首帧就按最终状态布局，避免高度跳变。
    final key = (platform: platform, trackId: song.id);
    var initialStatus = ref.read(recommendationStatusProvider(key)).value;
    if (initialStatus == null) {
      try {
        initialStatus = await ref.read(
          recommendationStatusProvider(key).future,
        );
      } catch (_) {
        // 查询失败时交给抽屉内部的兜底检查，不阻塞推荐。
      }
      if (!context.mounted) {
        return;
      }
    }

    final result = await showRecommendToPoolSheet(
      context,
      platform: platform,
      song: song,
      initialStatus: initialStatus,
    );
    if (!context.mounted) {
      return;
    }
    if (result != null) {
      // 推荐或删除后刷新缓存，下次打开抽屉直接展示最新状态。
      ref.invalidate(recommendationStatusProvider(key));
    }
    switch (result) {
      case RecommendToPoolResult.recommended:
        _showTip(context, '已推荐到歌曲池');
      case RecommendToPoolResult.removed:
        _showTip(context, '已删除推荐');
      case null:
        break;
    }
  } finally {
    _recommendSheetBusy = false;
  }
}

/// 派对入口：占位用的底部 sheet，后续接入一起听/派对房间。
void _showPartySheet(BuildContext context) {
  showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (modalContext) {
      final theme = Theme.of(modalContext);
      return SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 4, 24, 32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.celebration_rounded,
                size: 36,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(height: 14),
              Text(
                '派对',
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '当前内容正在开发中',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () => Navigator.of(modalContext).pop(),
                  child: const Text('知道了'),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

class _EmptyPlayer extends StatelessWidget {
  const _EmptyPlayer({required this.onClose});

  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '暂无播放内容',
            style: theme.textTheme.titleMedium?.copyWith(
              color: theme.colorScheme.onPrimaryContainer,
            ),
          ),
          const SizedBox(height: 12),
          TextButton(onPressed: onClose, child: const Text('返回')),
        ],
      ),
    );
  }
}

class _PlayerTopBar extends ConsumerWidget {
  const _PlayerTopBar({
    required this.onCollapse,
    required this.onShowParty,
    required this.onShowQueue,
  });

  final VoidCallback onCollapse;
  final VoidCallback onShowParty;
  final VoidCallback onShowQueue;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final discovering = ref.watch(
      playerControllerProvider.select((state) => state.isDiscovering),
    );

    return SizedBox(
      height: 64,
      child: Row(
        children: [
          const SizedBox(width: 14),
          _CircleActionButton(
            size: 42,
            background: colors.onPrimary.withValues(alpha: 0.7),
            foreground: colors.primary,
            icon: Icons.keyboard_arrow_down_rounded,
            iconSize: 26,
            tooltip: '收起',
            onTap: onCollapse,
          ),
          const SizedBox(width: 18),
          // 标题独占剩余空间：若与 Spacer 同时争抢剩余宽度，
          // 标题用不完的部分会变成行尾空余，把右侧按钮推离右边缘。
          Expanded(
            child: Text(
              discovering ? '随机推荐' : '正在播放',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelLarge?.copyWith(
                fontWeight: FontWeight.w600,
                color: colors.onPrimaryContainer,
              ),
            ),
          ),
          _PartyActionButton(onTap: onShowParty),
          // 发现新歌模式没有播放队列，不提供队列入口。
          if (!discovering) ...[
            const SizedBox(width: 6),
            _QueueActionButton(onTap: onShowQueue),
          ],
          const SizedBox(width: 14),
        ],
      ),
    );
  }
}

class _CircleActionButton extends StatelessWidget {
  const _CircleActionButton({
    required this.size,
    required this.background,
    required this.foreground,
    required this.icon,
    required this.onTap,
    this.iconSize = 24,
    this.tooltip,
  });

  final double size;
  final Color background;
  final Color foreground;
  final IconData icon;
  final double iconSize;
  final String? tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final button = SizedBox(
      width: size,
      height: size,
      child: Material(
        color: background,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: Center(
            child: Icon(icon, size: iconSize, color: foreground),
          ),
        ),
      ),
    );

    final label = tooltip;
    if (label == null) {
      return button;
    }
    return Tooltip(message: label, child: button);
  }
}

class _PartyActionButton extends StatelessWidget {
  const _PartyActionButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    const shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.only(
        topLeft: Radius.circular(50),
        bottomLeft: Radius.circular(50),
        topRight: Radius.circular(6),
        bottomRight: Radius.circular(6),
      ),
    );

    return Tooltip(
      message: '派对',
      child: SizedBox(
        width: 50,
        height: 42,
        child: Material(
          color: colors.onPrimary.withValues(alpha: 0.7),
          shape: shape,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            customBorder: shape,
            child: Center(
              child: Icon(
                Icons.celebration_rounded,
                size: 22,
                color: colors.primary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _QueueActionButton extends StatelessWidget {
  const _QueueActionButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    const shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.only(
        topLeft: Radius.circular(6),
        topRight: Radius.circular(50),
        bottomLeft: Radius.circular(6),
        bottomRight: Radius.circular(50),
      ),
    );

    return Tooltip(
      message: '播放队列',
      child: SizedBox(
        width: 50,
        height: 42,
        child: Material(
          color: colors.onPrimary.withValues(alpha: 0.7),
          shape: shape,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            customBorder: shape,
            child: Center(
              child: Icon(
                Icons.queue_music_rounded,
                size: 22,
                color: colors.primary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PlayerCover extends ConsumerWidget {
  const _PlayerCover();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = Theme.of(context).colorScheme;
    final track = ref.watch(
      playerControllerProvider.select((state) => state.track),
    );
    final platform = ref.watch(
      playerControllerProvider.select((state) => state.platform),
    );
    final playing = ref.watch(
      playerControllerProvider.select((state) => state.isPlaying),
    );

    // 列表缩略图作为占位，大图加载完成后再替换，避免出现大块空白。
    final thumbUrl = track?.coverUrl;
    final coverUrl = PlayerCover.highRes(platform, thumbUrl);

    Widget buildFallback(double size) => CoverArt(size: size, radius: 18);

    return LayoutBuilder(
      builder: (context, constraints) {
        final size = math.min(
          constraints.maxWidth,
          math.max(0.0, constraints.maxHeight),
        );
        final devicePixelRatio = MediaQuery.devicePixelRatioOf(context);
        final cacheWidth = math.max(1, (size * devicePixelRatio).round());

        Widget buildThumb() {
          if (thumbUrl == null || thumbUrl.isEmpty) {
            return ColoredBox(color: colors.surfaceContainerHigh);
          }
          return CachedNetworkImage(
            imageUrl: thumbUrl,
            httpHeaders: coverImageHeaders,
            fit: BoxFit.cover,
            memCacheWidth: cacheWidth,
            fadeInDuration: Duration.zero,
          );
        }

        return AnimatedScale(
          scale: playing ? 1 : 0.95,
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(18),
            child: SizedBox(
              width: size,
              height: size,
              child: coverUrl == null || coverUrl.isEmpty
                  ? buildFallback(size)
                  : CachedNetworkImage(
                      imageUrl: coverUrl,
                      httpHeaders: coverImageHeaders,
                      fit: BoxFit.cover,
                      memCacheWidth: cacheWidth,
                      fadeInDuration: const Duration(milliseconds: 220),
                      placeholder: (context, _) => buildThumb(),
                      errorWidget: (context, _, _) => buildThumb(),
                    ),
            ),
          ),
        );
      },
    );
  }
}

class _SongMetadata extends ConsumerWidget {
  const _SongMetadata();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final track = ref.watch(
      playerControllerProvider.select((state) => state.track),
    );
    final loading = ref.watch(
      playerControllerProvider.select((state) => state.isLoading),
    );

    return SizedBox(
      height: 70,
      child: Row(
        children: [
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  track?.title ?? '',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: colors.onPrimaryContainer,
                    height: 1.15,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  track?.artist ?? '',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w500,
                    letterSpacing: 0,
                    color: colors.onPrimaryContainer.withValues(alpha: 0.7),
                  ),
                ),
              ],
            ),
          ),
          SizedBox(
            width: 48,
            height: 48,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 220),
              child: loading
                  ? Container(
                      key: const ValueKey('loading'),
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: colors.onPrimary.withValues(alpha: 0.8),
                      ),
                      child: Center(
                        child: SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.4,
                            color: colors.primary,
                          ),
                        ),
                      ),
                    )
                  : const SizedBox.shrink(key: ValueKey('idle')),
            ),
          ),
          const SizedBox(width: 12),
          _CircleActionButton(
            size: 48,
            background: colors.onPrimary.withValues(alpha: 0.8),
            foreground: colors.primary,
            icon: Icons.lyrics_rounded,
            tooltip: '歌词',
            onTap: () => context.push<void>('/lyrics'),
          ),
        ],
      ),
    );
  }
}

class _ProgressSection extends ConsumerStatefulWidget {
  const _ProgressSection();

  @override
  ConsumerState<_ProgressSection> createState() => _ProgressSectionState();
}

class _ProgressSectionState extends ConsumerState<_ProgressSection> {
  static const _seekTolerance = Duration(milliseconds: 750);
  static const _seekTimeout = Duration(seconds: 3);

  double? _dragFraction;
  double? _pendingFraction;
  Timer? _pendingTimer;

  /// 位置是高频广播；只有进度条与拖动回填逻辑消费它。
  late final ValueNotifier<Duration> _position;
  Duration _totalDuration = Duration.zero;

  @override
  void initState() {
    super.initState();
    _position = ref.read(playerPositionProvider);
    _position.addListener(_handlePositionForPending);
  }

  /// 播放器实际位置追上用户目标后，再把控制权交还给真实进度。
  void _handlePositionForPending() {
    final pending = _pendingFraction;
    if (pending == null || _dragFraction != null) {
      return;
    }
    final targetMs = (_totalDuration.inMilliseconds * pending).round();
    if ((_position.value.inMilliseconds - targetMs).abs() <=
        _seekTolerance.inMilliseconds) {
      _pendingTimer?.cancel();
      _pendingTimer = null;
      setState(() => _pendingFraction = null);
    }
  }

  @override
  void dispose() {
    _position.removeListener(_handlePositionForPending);
    _pendingTimer?.cancel();
    super.dispose();
  }

  void _clearPending() {
    _pendingTimer?.cancel();
    _pendingTimer = null;
    if (_dragFraction != null || _pendingFraction != null) {
      setState(() {
        _dragFraction = null;
        _pendingFraction = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final duration = ref.watch(
      playerControllerProvider.select((state) => state.duration),
    );
    final track = ref.watch(
      playerControllerProvider.select((state) => state.track),
    );
    final playing = ref.watch(
      playerControllerProvider.select((state) => state.isPlaying),
    );
    final quality = ref.watch(playbackQualityProvider);
    final switchingQuality = ref.watch(
      playerControllerProvider.select((state) => state.isSwitchingQuality),
    );
    final platform = ref.watch(
      playerControllerProvider.select((state) => state.platform),
    );
    // 播客只有上传时的原始音频，不提供音质切换。
    final showQuality = platform != SearchPlatform.podcast;

    final totalDuration = duration != null && duration > Duration.zero
        ? duration
        : (track?.duration ?? Duration.zero);
    _totalDuration = totalDuration;

    // 换歌后丢弃上一首遗留的拖动/目标位置。
    ref.listen(playerControllerProvider.select((state) => state.track?.id), (
      previous,
      next,
    ) {
      if (previous != next) {
        _clearPending();
      }
    });

    final timeStyle = theme.textTheme.bodySmall?.copyWith(
      fontSize: 12,
      fontWeight: FontWeight.w600,
      color: colors.onPrimaryContainer,
    );

    return SizedBox(
      height: 70,
      child: ValueListenableBuilder<Duration>(
        valueListenable: _position,
        builder: (context, position, _) {
          final progress = totalDuration.inMilliseconds > 0
              ? (position.inMilliseconds / totalDuration.inMilliseconds)
                    .clamp(0.0, 1.0)
                    .toDouble()
              : 0.0;
          final dragging = _dragFraction != null;
          final displayFraction = _dragFraction ?? _pendingFraction ?? progress;
          // 拖动时左侧保留真实播放位置，目标位置单独用胶囊显示；
          // 松手后的等待阶段则让左侧直接停在用户选择的位置。
          final displayPosition =
              totalDuration * (dragging ? progress : displayFraction);

          return Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              WaveProgressSlider(
                value: displayFraction,
                playing: playing,
                activeColor: colors.onPrimaryContainer,
                inactiveColor: colors.onPrimaryContainer.withValues(alpha: 0.2),
                thumbColor: colors.onPrimaryContainer,
                onChanged: (value) {
                  _pendingTimer?.cancel();
                  _pendingTimer = null;
                  setState(() {
                    _dragFraction = value;
                    _pendingFraction = null;
                  });
                },
                onChangeEnd: (value) {
                  _pendingTimer?.cancel();
                  setState(() {
                    _dragFraction = null;
                    _pendingFraction = value;
                  });
                  _pendingTimer = Timer(_seekTimeout, () {
                    if (!mounted || _pendingFraction != value) {
                      return;
                    }
                    setState(() => _pendingFraction = null);
                  });
                  ref
                      .read(playerControllerProvider.notifier)
                      .seek(totalDuration * value);
                },
              ),
              const SizedBox(height: 2),
              SizedBox(
                height: 24,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Row(
                      children: [
                        Text(
                          _formatDuration(displayPosition),
                          style: timeStyle,
                        ),
                        _SeekTargetIndicator(
                          label: dragging
                              ? _formatDuration(totalDuration * _dragFraction!)
                              : null,
                          background: colors.primary,
                          foreground: colors.onPrimary,
                        ),
                        const Spacer(),
                        Text(_formatDuration(totalDuration), style: timeStyle),
                      ],
                    ),
                    if (showQuality)
                      _QualityTag(
                        label: quality.label,
                        loading: switchingQuality,
                        background: colors.onPrimaryContainer.withValues(
                          alpha: 0.14,
                        ),
                        foreground: colors.onPrimaryContainer.withValues(
                          alpha: 0.96,
                        ),
                        onTap: () => showPlaybackQualitySheet(context),
                      ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  String _formatDuration(Duration duration) {
    final totalSeconds = duration.inSeconds.clamp(0, 359999).toInt();
    final minutes = totalSeconds ~/ 60;
    final seconds = totalSeconds % 60;
    return '$minutes:${seconds.toString().padLeft(2, '0')}';
  }
}

/// 拖动进度条时的目标时长胶囊。
///
/// 模仿 SPICaMusic：拖动期间在真实播放时间右侧出现，带水平展开 + 淡入动画；
/// 松手后随退出动画收回。[label] 为 null 时隐藏。
class _SeekTargetIndicator extends StatelessWidget {
  const _SeekTargetIndicator({
    required this.label,
    required this.background,
    required this.foreground,
  });

  final String? label;
  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final label = this.label;

    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 180),
      reverseDuration: const Duration(milliseconds: 140),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      layoutBuilder: (currentChild, previousChildren) => Stack(
        alignment: Alignment.centerLeft,
        children: [...previousChildren, ?currentChild],
      ),
      transitionBuilder: (child, animation) => SizeTransition(
        sizeFactor: animation,
        axis: Axis.horizontal,
        alignment: Alignment.centerLeft,
        child: FadeTransition(
          opacity: animation,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.86, end: 1).animate(animation),
            alignment: Alignment.centerLeft,
            child: child,
          ),
        ),
      ),
      child: label == null
          ? const SizedBox.shrink(key: ValueKey('seek-target-empty'))
          : Padding(
              key: const ValueKey('seek-target'),
              padding: const EdgeInsets.only(left: 8),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: background,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  child: Text(
                    label,
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: foreground,
                    ),
                  ),
                ),
              ),
            ),
    );
  }
}

/// 进度条下方的音质标签，点击打开音质选择抽屉。
class _QualityTag extends StatelessWidget {
  const _QualityTag({
    required this.label,
    required this.background,
    required this.foreground,
    required this.onTap,
    this.loading = false,
  });

  final String label;
  final Color background;
  final Color foreground;
  final VoidCallback onTap;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Semantics(
      button: true,
      label: loading ? '正在切换播放音质' : '播放音质：$label',
      child: Material(
        color: background,
        borderRadius: BorderRadius.circular(999),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (loading)
                  SizedBox(
                    width: 10,
                    height: 10,
                    child: CircularProgressIndicator(
                      strokeWidth: 1.6,
                      color: foreground,
                    ),
                  )
                else
                  Icon(Icons.graphic_eq_rounded, size: 12, color: foreground),
                const SizedBox(width: 4),
                Text(
                  label,
                  style: theme.textTheme.labelSmall?.copyWith(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: foreground,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PlaybackControls extends ConsumerWidget {
  const _PlaybackControls();

  /// 切歌失败时保持当前歌曲继续播放，并把原因提示给用户。
  Future<void> _skip(
    BuildContext context,
    WidgetRef ref,
    Future<bool> Function() action,
  ) async {
    final started = await action();
    if (started || !context.mounted) {
      return;
    }
    final message = ref.read(playerControllerProvider).error;
    if (message != null) {
      _showTip(context, message);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playing = ref.watch(
      playerControllerProvider.select((state) => state.isPlaying),
    );
    final playMode = ref.watch(
      playerControllerProvider.select((state) => state.playMode),
    );
    final canSkip = ref.watch(
      playerControllerProvider.select((state) => state.queue.length > 1),
    );
    final isDiscovering = ref.watch(
      playerControllerProvider.select((state) => state.isDiscovering),
    );
    final platform = ref.watch(
      playerControllerProvider.select((state) => state.platform),
    );
    final track = ref.watch(
      playerControllerProvider.select((state) => state.track),
    );
    final isFavorite = ref.watch(
      favoritesControllerProvider.select(
        (state) => platform == null || track == null
            ? false
            : state.contains(platform, track.id),
      ),
    );

    // 提前预取推荐状态：打开「推荐」抽屉时直接采用已知结果，
    // 不再先显示「检查中」再切换内容，从而保持抽屉高度稳定。
    if (!isDiscovering &&
        platform != null &&
        track != null &&
        platform != SearchPlatform.podcast) {
      ref.watch(
        recommendationStatusProvider((platform: platform, trackId: track.id)),
      );
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: SizedBox(
            height: 80,
            child: _TransportRow(
              playing: playing,
              previousEnabled: canSkip && !isDiscovering,
              nextEnabled: canSkip || isDiscovering,
              onPrevious: () => _skip(
                context,
                ref,
                () => ref.read(playerControllerProvider.notifier).previous(),
              ),
              onPlayPause: () =>
                  ref.read(playerControllerProvider.notifier).togglePlay(),
              onNext: () => _skip(
                context,
                ref,
                () => ref.read(playerControllerProvider.notifier).next(),
              ),
            ),
          ),
        ),
        const SizedBox(height: 14),
        _BottomToggleRow(
          playMode: playMode,
          discovering: isDiscovering,
          showRecommend: platform != SearchPlatform.podcast,
          onPlayMode: () {
            AppHaptics.selectionClick();
            ref.read(playerControllerProvider.notifier).cyclePlayMode();
          },
          onRecommend: () {
            AppHaptics.selectionClick();
            _showRecommendSheet(context, ref);
          },
          isFavorite: isFavorite,
          onToggleFavorite: () {
            if (platform == null || track == null) {
              return;
            }
            AppHaptics.selectionClick();
            ref.read(favoritesControllerProvider.notifier).toggle((
              platform: platform,
              song: track,
            ));
          },
          onAddToPlaylist: () {
            if (platform == null || track == null) {
              return;
            }
            AppHaptics.mediumImpact();
            showPlaylistPickerSheet(
              context,
              song: (platform: platform, song: track),
            );
          },
        ),
      ],
    );
  }
}

enum _TransportButton { previous, playPause, next }

class _TransportRow extends StatefulWidget {
  const _TransportRow({
    required this.playing,
    required this.previousEnabled,
    required this.nextEnabled,
    required this.onPrevious,
    required this.onPlayPause,
    required this.onNext,
  });

  final bool playing;
  final bool previousEnabled;
  final bool nextEnabled;
  final VoidCallback onPrevious;
  final VoidCallback onPlayPause;
  final VoidCallback onNext;

  @override
  State<_TransportRow> createState() => _TransportRowState();
}

class _TransportRowState extends State<_TransportRow> {
  _TransportButton? _pressed;
  Timer? _releaseTimer;

  @override
  void dispose() {
    _releaseTimer?.cancel();
    super.dispose();
  }

  void _press(_TransportButton button, VoidCallback action) {
    AppHaptics.selectionClick();
    _releaseTimer?.cancel();
    setState(() => _pressed = button);
    _releaseTimer = Timer(
      button == _TransportButton.playPause
          ? const Duration(milliseconds: 260)
          : const Duration(milliseconds: 620),
      () {
        if (mounted) {
          setState(() => _pressed = null);
        }
      },
    );
    action();
  }

  double _weightFor(_TransportButton button) {
    final pressed = _pressed;
    if (pressed == null) {
      return 1;
    }
    return pressed == button ? 1.1 : 0.65;
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return LayoutBuilder(
      builder: (context, constraints) {
        const spacing = 6.0;
        final totalWidth = math.max(0.0, constraints.maxWidth - spacing * 2);
        final weightSum =
            _weightFor(_TransportButton.previous) +
            _weightFor(_TransportButton.playPause) +
            _weightFor(_TransportButton.next);

        double widthOf(_TransportButton button) =>
            totalWidth * _weightFor(button) / weightSum;

        return Row(
          children: [
            _TransportButtonView(
              width: widthOf(_TransportButton.previous),
              color: colors.secondaryFixedDim,
              iconColor: colors.onSecondaryFixed,
              icon: Icons.skip_previous_rounded,
              iconSize: 32,
              borderRadius: BorderRadius.circular(80),
              enabled: widget.previousEnabled,
              onTap: () => _press(_TransportButton.previous, widget.onPrevious),
            ),
            const SizedBox(width: spacing),
            _TransportButtonView(
              width: widthOf(_TransportButton.playPause),
              color: colors.tertiaryFixedDim,
              iconColor: colors.onTertiaryFixed,
              icon: widget.playing
                  ? Icons.pause_rounded
                  : Icons.play_arrow_rounded,
              iconSize: 36,
              borderRadius: BorderRadius.circular(widget.playing ? 26 : 60),
              onTap: () =>
                  _press(_TransportButton.playPause, widget.onPlayPause),
            ),
            const SizedBox(width: spacing),
            _TransportButtonView(
              width: widthOf(_TransportButton.next),
              color: colors.secondaryFixedDim,
              iconColor: colors.onSecondaryFixed,
              icon: Icons.skip_next_rounded,
              iconSize: 32,
              borderRadius: BorderRadius.circular(80),
              enabled: widget.nextEnabled,
              onTap: () => _press(_TransportButton.next, widget.onNext),
            ),
          ],
        );
      },
    );
  }
}

class _TransportButtonView extends StatelessWidget {
  const _TransportButtonView({
    required this.width,
    required this.color,
    required this.iconColor,
    required this.icon,
    required this.iconSize,
    required this.borderRadius,
    required this.onTap,
    this.enabled = true,
  });

  final double width;
  final Color color;
  final Color iconColor;
  final IconData icon;
  final double iconSize;
  final BorderRadius borderRadius;
  final VoidCallback onTap;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: enabled ? 1 : 0.45,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        width: width,
        height: double.infinity,
        decoration: BoxDecoration(color: color, borderRadius: borderRadius),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: enabled ? onTap : null,
            customBorder: RoundedRectangleBorder(borderRadius: borderRadius),
            child: Center(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 160),
                transitionBuilder: (child, animation) =>
                    FadeTransition(opacity: animation, child: child),
                child: Icon(
                  icon,
                  key: ValueKey(icon),
                  size: iconSize,
                  color: iconColor,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _BottomToggleRow extends StatelessWidget {
  const _BottomToggleRow({
    required this.playMode,
    required this.discovering,
    this.showRecommend = true,
    required this.onPlayMode,
    required this.onRecommend,
    required this.isFavorite,
    required this.onToggleFavorite,
    required this.onAddToPlaylist,
  });

  final PlayMode playMode;

  /// 发现新歌模式下歌曲本身就来自歌曲池，不能再推荐回池里；
  /// 同时也没有播放队列，因此只保留收藏按钮。
  final bool discovering;

  /// 播客不是平台歌曲，不提供“推荐到歌曲池”。
  final bool showRecommend;

  final VoidCallback onPlayMode;
  final VoidCallback onRecommend;
  final bool isFavorite;
  final VoidCallback onToggleFavorite;
  final VoidCallback onAddToPlaylist;

  IconData get _playModeIcon => switch (playMode) {
    PlayMode.shuffle => Icons.shuffle_rounded,
    PlayMode.listLoop => Icons.repeat_rounded,
    PlayMode.singleLoop => Icons.repeat_one_rounded,
  };

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 26),
      child: Container(
        height: 72,
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          color: colors.surfaceContainerLowest.withValues(alpha: 0.7),
          borderRadius: BorderRadius.circular(60),
        ),
        child: Row(
          children: [
            if (!discovering) ...[
              Expanded(
                child: _ToggleSegment(
                  icon: _playModeIcon,
                  label: playMode.label,
                  tooltip: playMode.label,
                  // 外侧跟随容器的药丸圆角，内侧保持 8。
                  radius: const BorderRadius.only(
                    topLeft: Radius.circular(60),
                    bottomLeft: Radius.circular(60),
                    topRight: Radius.circular(8),
                    bottomRight: Radius.circular(8),
                  ),
                  onTap: onPlayMode,
                ),
              ),
              if (showRecommend) ...[
                const SizedBox(width: 6),
                Expanded(
                  child: _ToggleSegment(
                    icon: Icons.send_rounded,
                    label: '推荐',
                    tooltip: '推荐到歌曲池',
                    radius: BorderRadius.circular(8),
                    onTap: onRecommend,
                  ),
                ),
              ],
              const SizedBox(width: 6),
            ],
            Expanded(
              child: _ToggleSegment(
                icon: isFavorite
                    ? Icons.favorite_rounded
                    : Icons.favorite_border_rounded,
                label: isFavorite ? '已收藏' : '收藏',
                active: isFavorite,
                // 长按已用于「加入歌单」，不再包 Tooltip 以免抢走长按手势。
                radius: discovering
                    ? BorderRadius.circular(60)
                    : const BorderRadius.only(
                        topLeft: Radius.circular(8),
                        bottomLeft: Radius.circular(8),
                        topRight: Radius.circular(60),
                        bottomRight: Radius.circular(60),
                      ),
                onTap: onToggleFavorite,
                onLongPress: onAddToPlaylist,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ToggleSegment extends StatelessWidget {
  const _ToggleSegment({
    required this.icon,
    required this.label,
    required this.radius,
    required this.onTap,
    this.onLongPress,
    this.active = false,
    this.tooltip,
  });

  final IconData icon;
  final String label;

  /// 两端按钮的外侧沿用容器的 60dp 药丸弧度，内侧保持 8。
  final BorderRadius radius;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  /// 收藏等开关型分段的高亮态。
  final bool active;

  /// 为 null 时不包 Tooltip：移动端 Tooltip 默认长按触发，会抢走长按手势。
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    final content = Semantics(
      button: true,
      label: label,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        decoration: BoxDecoration(
          color: active
              ? colors.primary.withValues(alpha: 0.16)
              : colors.onSurface.withValues(alpha: 0.07),
          borderRadius: radius,
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            onLongPress: onLongPress,
            customBorder: RoundedRectangleBorder(borderRadius: radius),
            child: Center(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 180),
                transitionBuilder: (child, animation) => ScaleTransition(
                  scale: Tween<double>(begin: 0.82, end: 1).animate(animation),
                  child: FadeTransition(opacity: animation, child: child),
                ),
                child: Icon(
                  icon,
                  key: ValueKey(icon),
                  size: 24,
                  color: active ? colors.primary : colors.onSurface,
                ),
              ),
            ),
          ),
        ),
      ),
    );

    final tooltip = this.tooltip;
    if (tooltip == null) {
      return content;
    }
    return Tooltip(message: tooltip, child: content);
  }
}
