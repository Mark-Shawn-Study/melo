import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/http_headers.dart';
import '../../../core/theme/cover_theme.dart';
import '../../../shared/widgets/cover_art.dart';
import '../../history/listening_history_controller.dart';
import '../../library/favorites_controller.dart';
import '../../library/playlists_controller.dart';
import '../../player/player_controller.dart';
import '../daily_recommendation_controller.dart';
import '../data/recommendation/daily_recommendation_models.dart';
import '../data/rem_default_playlist_repository.dart';

/// 首页「你的 REM」栏目。
///
/// 每天从收听历史里打捞「曾经喜欢、最近没怎么听」的歌：中心是一张圆形
/// 大封面，右下角是取色于封面的播放按钮，其它形状的小封面散落在四周。
/// 点击任意封面会从该曲开始播放今天的推荐队列。
class YourRemSection extends ConsumerWidget {
  const YourRemSection({super.key});

  static const double _height = 348;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final history = ref.watch(listeningHistoryControllerProvider);
    final favorites = ref.watch(favoritesControllerProvider);
    final playlists = ref.watch(playlistsControllerProvider);
    final recommendation = ref.watch(dailyRecommendationProvider);
    final tracks = recommendation.value?.tracks ?? const <RecommendedTrack>[];

    final ready = history.loaded && favorites.loaded && playlists.loaded;
    if (!ready || (recommendation.isLoading && tracks.isEmpty)) {
      return const _RemStatus(loading: true);
    }
    if (tracks.isEmpty) {
      return _RemStatus(error: recommendation.hasError);
    }

    final isFallback = recommendation.value?.isFallback ?? false;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: _height,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final layout = _RemLayout.of(constraints.maxWidth, tracks);

              return Stack(
                children: [
                  Positioned(
                    left: 0,
                    right: 0,
                    top: 92,
                    bottom: 4,
                    child: _RemTextWall(tracks: tracks),
                  ),
                  Positioned(
                    left: 0,
                    top: 22,
                    child: _RemTitle(count: tracks.length),
                  ),
                  Positioned(
                    right: 0,
                    top: 20,
                    child: _RemOpenButton(
                      onTap: () => context.push<void>('/rem'),
                    ),
                  ),
                  for (var index = 0; index < layout.bubbles.length; index++)
                    Positioned(
                      left:
                          layout.bubbles[index].center.dx -
                          layout.bubbles[index].size / 2,
                      top:
                          layout.bubbles[index].center.dy -
                          layout.bubbles[index].size / 2,
                      child: Transform.rotate(
                        angle: layout.bubbles[index].rotation,
                        child: _CoverBubble(
                          track: layout.bubbles[index].track,
                          shape: layout.bubbles[index].shape,
                          size: layout.bubbles[index].size,
                          onTap: () => _play(context, ref, tracks, index + 1),
                        ),
                      ),
                    ),
                  Positioned(
                    left: layout.heroCenter.dx - layout.heroSize / 2,
                    top: layout.heroCenter.dy - layout.heroSize / 2,
                    child: _RemHeroCircle(
                      track: tracks.first,
                      size: layout.heroSize,
                      onTap: () => _play(context, ref, tracks, 0),
                    ),
                  ),
                ],
              );
            },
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
        );
    if (ok || !context.mounted) {
      return;
    }

    final message = ref.read(playerControllerProvider).error ?? '获取播放地址失败';
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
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

/// 中心大圆与四周小封面的位置：围绕中心圆错落分布，避免相互遮挡。
class _RemLayout {
  const _RemLayout({
    required this.heroSize,
    required this.heroCenter,
    required this.bubbles,
  });

  final double heroSize;
  final Offset heroCenter;
  final List<_PlacedCover> bubbles;

  factory _RemLayout.of(double width, List<RecommendedTrack> tracks) {
    const edge = 20.0;
    final heroSize = (width * 0.44).clamp(140.0, 170.0).toDouble();
    final heroCenter = Offset(width / 2, (96.0 + 332.0) / 2);

    const slots =
        <
          ({
            _CoverShape shape,
            double fx,
            double fy,
            double scale,
            double rotation,
          })
        >[
          (
            shape: _CoverShape.star,
            fx: 0.10,
            fy: 0.43,
            scale: 0.17,
            rotation: 0.12,
          ),
          (
            shape: _CoverShape.squircle,
            fx: 0.90,
            fy: 0.40,
            scale: 0.16,
            rotation: -0.16,
          ),
          (
            shape: _CoverShape.leaf,
            fx: 0.14,
            fy: 0.78,
            scale: 0.19,
            rotation: -0.12,
          ),
          (
            shape: _CoverShape.arch,
            fx: 0.86,
            fy: 0.80,
            scale: 0.175,
            rotation: 0.10,
          ),
        ];

    final bubbles = <_PlacedCover>[];
    for (var index = 0; index < slots.length; index++) {
      final trackIndex = index + 1;
      if (trackIndex >= tracks.length) {
        break;
      }

      final slot = slots[index];
      final size = (width * slot.scale).clamp(48.0, 72.0).toDouble();
      final half = size / 2;
      final centerX = (width * slot.fx)
          .clamp(edge + half, width - edge - half)
          .toDouble();
      final centerY = (YourRemSection._height * slot.fy)
          .clamp(edge + half, YourRemSection._height - edge - half)
          .toDouble();
      bubbles.add(
        _PlacedCover(
          track: tracks[trackIndex],
          shape: slot.shape,
          size: size,
          center: Offset(centerX, centerY),
          rotation: slot.rotation,
        ),
      );
    }

    return _RemLayout(
      heroSize: heroSize,
      heroCenter: heroCenter,
      bubbles: bubbles,
    );
  }
}

enum _CoverShape { squircle, arch, leaf, star }

class _PlacedCover {
  const _PlacedCover({
    required this.track,
    required this.shape,
    required this.size,
    required this.center,
    required this.rotation,
  });

  final RecommendedTrack track;
  final _CoverShape shape;
  final double size;
  final Offset center;
  final double rotation;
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

class _CoverBubble extends StatelessWidget {
  const _CoverBubble({
    required this.track,
    required this.shape,
    required this.size,
    required this.onTap,
  });

  final RecommendedTrack track;
  final _CoverShape shape;
  final double size;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    final fallback = const SongCoverFallback();
    final url = track.song.coverUrl;
    final image = url == null || url.isEmpty
        ? fallback
        : CachedNetworkImage(
            imageUrl: url,
            httpHeaders: coverImageHeaders,
            fit: BoxFit.cover,
            memCacheWidth: (size * MediaQuery.devicePixelRatioOf(context))
                .round()
                .clamp(96, 720),
            fadeInDuration: const Duration(milliseconds: 220),
            placeholder: (context, url) => fallback,
            errorWidget: (context, url, error) => fallback,
          );

    return Semantics(
      button: true,
      label: '${track.song.title} · ${track.song.artist} · ${track.reason}',
      child: Tooltip(
        message: track.reason,
        child: GestureDetector(
          onTap: onTap,
          behavior: HitTestBehavior.opaque,
          child: SizedBox(
            width: size,
            height: size,
            child: _clip(
              ColoredBox(
                color: scheme.surface,
                child: Padding(
                  padding: const EdgeInsets.all(3),
                  child: _clip(image, size - 6),
                ),
              ),
              size,
            ),
          ),
        ),
      ),
    );
  }

  /// 用同一套形状裁切外层描边与内层封面，得到贴纸式的白边效果。
  Widget _clip(Widget child, double extent) {
    switch (shape) {
      case _CoverShape.squircle:
        return ClipRRect(
          borderRadius: BorderRadius.circular(extent * 0.32),
          child: child,
        );
      case _CoverShape.arch:
        return ClipRRect(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(extent * 0.5),
            bottom: Radius.circular(extent * 0.16),
          ),
          child: child,
        );
      case _CoverShape.leaf:
        return ClipRRect(
          borderRadius: BorderRadius.only(
            topLeft: Radius.circular(extent * 0.5),
            bottomRight: Radius.circular(extent * 0.5),
            topRight: Radius.circular(extent * 0.12),
            bottomLeft: Radius.circular(extent * 0.12),
          ),
          child: child,
        );
      case _CoverShape.star:
        return ClipPath(clipper: _StarClipper(), child: child);
    }
  }
}

/// 圆角五角星：让封面看起来像一枚别在回忆里的徽章。
class _StarClipper extends CustomClipper<Path> {
  @override
  Path getClip(Size size) {
    const pointCount = 5;
    final outer = size.shortestSide / 2;
    final inner = outer * 0.46;
    final center = size.center(Offset.zero);

    final vertices = <Offset>[];
    for (var i = 0; i < pointCount * 2; i++) {
      final radius = i.isEven ? outer : inner;
      final angle = -math.pi / 2 + i * math.pi / pointCount;
      vertices.add(
        center + Offset(math.cos(angle) * radius, math.sin(angle) * radius),
      );
    }

    final corner = outer * 0.16;
    final path = Path();
    for (var i = 0; i < vertices.length; i++) {
      final current = vertices[i];
      final previous = vertices[(i - 1 + vertices.length) % vertices.length];
      final next = vertices[(i + 1) % vertices.length];

      final incoming = current - previous;
      final outgoing = next - current;
      final start = current - incoming / incoming.distance * corner;
      final end = current + outgoing / outgoing.distance * corner;

      if (i == 0) {
        path.moveTo(start.dx, start.dy);
      } else {
        path.lineTo(start.dx, start.dy);
      }
      path.quadraticBezierTo(current.dx, current.dy, end.dx, end.dy);
    }
    path.close();
    return path;
  }

  @override
  bool shouldReclip(covariant CustomClipper<Path> oldClipper) => false;
}

/// 中心圆形大封面：右下角挂一枚取色于该封面的圆角方形播放按钮。
class _RemHeroCircle extends StatefulWidget {
  const _RemHeroCircle({
    required this.track,
    required this.size,
    required this.onTap,
  });

  final RecommendedTrack track;
  final double size;
  final VoidCallback onTap;

  @override
  State<_RemHeroCircle> createState() => _RemHeroCircleState();
}

class _RemHeroCircleState extends State<_RemHeroCircle> {
  late Future<CoverTheme> _theme;

  Future<CoverTheme> _load(String? url) {
    if (url == null || url.isEmpty) {
      return Future.value(CoverTheme.fallback);
    }
    return CoverTheme.load(url);
  }

  @override
  void initState() {
    super.initState();
    _theme = _load(widget.track.song.coverUrl);
  }

  @override
  void didUpdateWidget(covariant _RemHeroCircle oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.track.song.coverUrl != widget.track.song.coverUrl) {
      _theme = _load(widget.track.song.coverUrl);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final track = widget.track;
    final size = widget.size;

    Widget coverFallback() {
      return const SongCoverFallback();
    }

    final url = track.song.coverUrl;
    final cover = url == null || url.isEmpty
        ? coverFallback()
        : CachedNetworkImage(
            imageUrl: url,
            httpHeaders: coverImageHeaders,
            fit: BoxFit.cover,
            memCacheWidth: (size * MediaQuery.devicePixelRatioOf(context))
                .round()
                .clamp(96, 720),
            fadeInDuration: const Duration(milliseconds: 220),
            placeholder: (context, url) => coverFallback(),
            errorWidget: (context, url, error) => coverFallback(),
          );

    return Semantics(
      button: true,
      label: '${track.song.title} · ${track.song.artist} · ${track.reason}',
      child: Tooltip(
        message: track.reason,
        child: SizedBox(
          width: size,
          height: size,
          child: Stack(
            children: [
              Positioned.fill(
                child: GestureDetector(
                  onTap: widget.onTap,
                  behavior: HitTestBehavior.opaque,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: scheme.surface,
                      shape: BoxShape.circle,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(4),
                      child: ClipOval(child: cover),
                    ),
                  ),
                ),
              ),
              Positioned(
                right: 0,
                bottom: 0,
                child: FutureBuilder<CoverTheme>(
                  future: _theme,
                  builder: (context, snapshot) {
                    final coverTheme =
                        snapshot.data ??
                        CoverTheme.cached(track.song.coverUrl) ??
                        CoverTheme.fallback;
                    return _CoverPlayButton(
                      scheme: coverTheme.schemeFor(theme.brightness),
                      ringColor: scheme.surface,
                      onPressed: widget.onTap,
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 圆角方形播放按钮，底色来自中心封面提取出的主题色。
class _CoverPlayButton extends StatelessWidget {
  const _CoverPlayButton({
    required this.scheme,
    required this.ringColor,
    this.onPressed,
  });

  final ColorScheme scheme;
  final Color ringColor;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: '播放回忆',
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: ringColor,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Padding(
          padding: const EdgeInsets.all(3),
          child: Material(
            color: scheme.primary,
            borderRadius: BorderRadius.circular(17),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onPressed,
              child: SizedBox(
                width: 52,
                height: 52,
                child: Icon(
                  Icons.play_arrow_rounded,
                  size: 30,
                  color: scheme.onPrimary,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 封面展示区的文字墙容器。
///
/// 当天歌单里的歌名以手写体铺满整个容器，作为封面的衬底；每条文字的颜色
/// 取自它自己封面的取色，大小与位置随机，但彼此不重叠且不越过容器边界。
/// 只展示中文、日文与英文歌名，其它语种的条目直接跳过。
class _RemTextWall extends StatefulWidget {
  const _RemTextWall({required this.tracks});

  static const double radius = 30;

  final List<RecommendedTrack> tracks;

  @override
  State<_RemTextWall> createState() => _RemTextWallState();
}

class _RemTextWallState extends State<_RemTextWall> {
  late Future<List<CoverTheme?>> _themes;

  @override
  void initState() {
    super.initState();
    _themes = _loadThemes();
  }

  Future<List<CoverTheme?>> _loadThemes() {
    return Future.wait([
      for (final track in widget.tracks) _loadTheme(track.song.coverUrl),
    ]);
  }

  Future<CoverTheme?> _loadTheme(String? url) async {
    if (url == null || url.isEmpty) {
      return null;
    }
    return CoverTheme.load(url);
  }

  @override
  void didUpdateWidget(covariant _RemTextWall oldWidget) {
    super.didUpdateWidget(oldWidget);
    var changed = oldWidget.tracks.length != widget.tracks.length;
    for (var index = 0; !changed && index < widget.tracks.length; index++) {
      changed = oldWidget.tracks[index].key != widget.tracks[index].key;
    }
    if (changed) {
      _themes = _loadThemes();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final textScaler = MediaQuery.textScalerOf(context);

    return ExcludeSemantics(
      child: FutureBuilder<List<CoverTheme?>>(
        future: _themes,
        builder: (context, snapshot) {
          final coverThemes = snapshot.data;

          return LayoutBuilder(
            builder: (context, constraints) {
              final size = Size(constraints.maxWidth, constraints.maxHeight);
              final scale = (size.width / 365).clamp(0.85, 1.2).toDouble();

              final entries = <({int index, String title})>[];
              var seed = 23;
              for (var index = 0; index < widget.tracks.length; index++) {
                final title = widget.tracks[index].song.title.trim();
                if (!_isWallTitleSupported(title)) {
                  continue;
                }
                entries.add((index: index, title: title));
                seed = (seed * 37 + title.hashCode) & 0x7fffffff;
              }

              final random = math.Random(seed);
              final minSize = 9.5 * scale;
              final maxSize = 27.0 * scale;
              final gap = 2.5 * scale;

              // 歌名重复几轮来填满文字墙；条目少时多铺几遍。
              final repeat = entries.length <= 6 ? 3 : 2;

              // 先随机字号，再按字号从大到小放置，让大字优先占位。
              final drafts = <_WallDraft>[
                for (var round = 0; round < repeat; round++)
                  for (final entry in entries)
                    _WallDraft(
                      index: entry.index,
                      title: entry.title,
                      fontSize:
                          minSize + random.nextDouble() * (maxSize - minSize),
                    ),
              ]..sort((a, b) => b.fontSize.compareTo(a.fontSize));

              final placedRects = <Rect>[];
              final lines = <Widget>[];

              for (final draft in drafts) {
                final color =
                    coverThemes?[draft.index]
                        ?.schemeFor(theme.brightness)
                        .primary ??
                    scheme.primary;

                var fontSize = draft.fontSize;
                Rect? placed;

                while (fontSize >= minSize * 0.7 && placed == null) {
                  final painter = TextPainter(
                    text: TextSpan(
                      text: draft.title,
                      style: _wallTextStyle(fontSize, color),
                    ),
                    textDirection: TextDirection.ltr,
                    textScaler: textScaler,
                    maxLines: 1,
                  )..layout();

                  final width = painter.width;
                  final height = painter.height;

                  if (width <= size.width && height <= size.height) {
                    for (var attempt = 0; attempt < 120; attempt++) {
                      final left =
                          random.nextDouble() *
                          math.max(0.0, size.width - width);
                      final top =
                          random.nextDouble() *
                          math.max(0.0, size.height - height);
                      final candidate = Rect.fromLTWH(left, top, width, height);

                      if (!_insideWallBounds(
                        candidate,
                        size,
                        _RemTextWall.radius,
                      )) {
                        continue;
                      }
                      if (placedRects.any(candidate.inflate(gap).overlaps)) {
                        continue;
                      }

                      placed = candidate;
                      break;
                    }
                  }

                  if (placed == null) {
                    fontSize *= 0.88;
                  }
                }

                if (placed == null) {
                  continue;
                }

                placedRects.add(placed);
                lines.add(
                  Positioned(
                    left: placed.left,
                    top: placed.top,
                    child: Text(
                      draft.title,
                      maxLines: 1,
                      softWrap: false,
                      style: _wallTextStyle(fontSize, color),
                    ),
                  ),
                );
              }

              return DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(_RemTextWall.radius),
                  color: Color.alphaBlend(
                    scheme.primary.withValues(alpha: 0.035),
                    scheme.surfaceContainerLow,
                  ),
                  border: Border.all(
                    color: scheme.outlineVariant.withValues(alpha: 0.35),
                  ),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(_RemTextWall.radius),
                  child: Stack(children: lines),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class _WallDraft {
  const _WallDraft({
    required this.index,
    required this.title,
    required this.fontSize,
  });

  final int index;
  final String title;
  final double fontSize;
}

/// 文字墙的统一样式；测量与绘制共用，保证摆放尺寸和实际渲染一致。
TextStyle _wallTextStyle(double fontSize, Color color) {
  return TextStyle(
    fontFamily: 'Yozai',
    fontSize: fontSize,
    height: 1.12,
    letterSpacing: 0.6,
    fontWeight: FontWeight.w400,
    color: color,
  );
}

/// 文字框必须完整落在圆角容器内，避免被圆角裁掉。
bool _insideWallBounds(Rect rect, Size size, double radius) {
  for (final point in <Offset>[
    rect.topLeft,
    rect.topRight,
    rect.bottomLeft,
    rect.bottomRight,
  ]) {
    if (point.dx < 0 ||
        point.dy < 0 ||
        point.dx > size.width ||
        point.dy > size.height) {
      return false;
    }

    final onLeft = point.dx < radius;
    final onRight = point.dx > size.width - radius;
    final onTop = point.dy < radius;
    final onBottom = point.dy > size.height - radius;
    if ((onLeft || onRight) && (onTop || onBottom)) {
      final center = Offset(
        onLeft ? radius : size.width - radius,
        onTop ? radius : size.height - radius,
      );
      if ((point - center).distance > radius) {
        return false;
      }
    }
  }
  return true;
}

/// 文字墙只接纳中文、日文和英文歌名；出现其它语种时整条跳过。
bool _isWallTitleSupported(String title) {
  if (title.isEmpty) {
    return false;
  }

  var hasWord = false;
  for (final rune in title.runes) {
    if (!_isWallRuneAllowed(rune)) {
      return false;
    }
    hasWord = hasWord || _isWallRuneWord(rune);
  }
  return hasWord;
}

/// 数字、拉丁字母、假名与汉字视为有效文字。
bool _isWallRuneWord(int rune) {
  if (rune >= 0x30 && rune <= 0x39) {
    return true;
  }
  if (rune >= 0x41 && rune <= 0x5A) {
    return true;
  }
  if (rune >= 0x61 && rune <= 0x7A) {
    return true;
  }
  if (rune >= 0x00C0 && rune <= 0x024F) {
    return true;
  }
  if (rune >= 0x3040 && rune <= 0x30FF) {
    return true;
  }
  if (rune >= 0x31F0 && rune <= 0x31FF) {
    return true;
  }
  if (rune >= 0x3400 && rune <= 0x4DBF) {
    return true;
  }
  if (rune >= 0x4E00 && rune <= 0x9FFF) {
    return true;
  }
  if (rune >= 0xF900 && rune <= 0xFAFF) {
    return true;
  }
  if (rune >= 0xFF10 && rune <= 0xFF19) {
    return true;
  }
  if (rune >= 0xFF21 && rune <= 0xFF3A) {
    return true;
  }
  if (rune >= 0xFF41 && rune <= 0xFF5A) {
    return true;
  }
  if (rune >= 0xFF66 && rune <= 0xFF9D) {
    return true;
  }
  return false;
}

/// 文字墙允许的标点与空白；白名单之外（韩文、西里尔文、emoji 等）整条跳过。
bool _isWallRuneAllowed(int rune) {
  if (_isWallRuneWord(rune)) {
    return true;
  }
  if (rune == 0x20 || rune == 0x00A0 || rune == 0x3000) {
    return true;
  }
  if (rune >= 0x21 && rune <= 0x2F) {
    return true;
  }
  if (rune >= 0x3A && rune <= 0x40) {
    return true;
  }
  if (rune >= 0x5B && rune <= 0x60) {
    return true;
  }
  if (rune >= 0x7B && rune <= 0x7E) {
    return true;
  }
  if (rune >= 0x00A1 && rune <= 0x00BF) {
    return true;
  }
  if (rune >= 0x2010 && rune <= 0x2027) {
    return true;
  }
  if (rune >= 0x3001 && rune <= 0x303F) {
    return true;
  }
  if (rune == 0x266A || rune == 0x266B || rune == 0x266C) {
    return true;
  }
  return false;
}
