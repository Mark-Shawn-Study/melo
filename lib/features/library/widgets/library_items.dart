import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../../core/network/http_headers.dart';
import '../../../shared/widgets/cover_art.dart';
import '../library_models.dart';

/// 歌曲行：沿用播放队列的卡片样式。
///
/// 当前曲用 tertiaryContainer 与大圆角高亮，不显示「正在播放」图标；
/// [trailing] 用于右侧拖拽手柄，为 null 时显示时长。
class LibrarySongRow extends StatelessWidget {
  const LibrarySongRow({
    super.key,
    required this.item,
    required this.isPlaying,
    required this.onTap,
    this.trailing,
    this.isLocked = false,
  });

  final LibrarySong item;
  final bool isPlaying;
  final VoidCallback onTap;

  /// 自定义行尾（右侧拖拽手柄）；为 null 时显示时长。
  final Widget? trailing;

  /// 未登录对应平台时置灰。仍可点击，由页面提示登录。
  final bool isLocked;

  static const double _height = 72;
  static const double _radius = 22;
  static const double _currentRadius = 36;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final song = item.song;
    final subtitle = [
      song.artist,
      song.album,
    ].where((value) => value.isNotEmpty).join(' · ');
    final radius = isPlaying ? _currentRadius : _radius;
    final coverRadius = isPlaying ? 21.0 : 10.0;
    final titleColor = isPlaying ? scheme.primary : scheme.onSurface;
    final subtitleColor = isPlaying
        ? scheme.primary.withValues(alpha: 0.8)
        : scheme.onSurfaceVariant;

    final row = Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
        height: _height,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: isPlaying
              ? scheme.tertiaryContainer
              : scheme.surfaceContainerLowest,
          borderRadius: BorderRadius.circular(radius),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.04),
              blurRadius: 3,
              offset: const Offset(0, 1),
            ),
          ],
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onTap,
            customBorder: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(radius),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Row(
                children: [
                  const SizedBox(width: 4),
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 240),
                    curve: Curves.easeOutCubic,
                    width: 42,
                    height: 42,
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(coverRadius),
                    ),
                    child: LibraryCover(
                      url: song.coverUrl,
                      radius: coverRadius,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        AnimatedDefaultTextStyle(
                          duration: const Duration(milliseconds: 240),
                          style:
                              theme.textTheme.bodyLarge?.copyWith(
                                fontWeight: isPlaying
                                    ? FontWeight.w700
                                    : FontWeight.w600,
                                color: titleColor,
                              ) ??
                              const TextStyle(),
                          child: Text(
                            song.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: subtitleColor,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  if (trailing != null)
                    trailing!
                  else
                    SizedBox(
                      width: 44,
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: Text(
                          _formatDuration(song.duration),
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ),
                  const SizedBox(width: 12),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    if (!isLocked) {
      return row;
    }
    return Tooltip(
      message: '登录${item.platform.label}账号后可播放',
      child: Opacity(opacity: 0.42, child: row),
    );
  }

  static String _formatDuration(Duration duration) {
    final minutes = duration.inMinutes;
    final seconds = duration.inSeconds.remainder(60);
    return '$minutes:${seconds.toString().padLeft(2, '0')}';
  }
}

/// 歌单卡：方形封面 + 标题 + 副标题（歌曲数 / 归属）。
class LibraryPlaylistCard extends StatelessWidget {
  const LibraryPlaylistCard({
    super.key,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.onTapDown,
    this.coverUrl,
    this.coverPath,
  });

  final String title;
  final String subtitle;
  final String? coverUrl;
  final String? coverPath;
  final VoidCallback onTap;

  /// 按下时提前准备详情数据；不影响正常的点击与滚动。
  final VoidCallback? onTapDown;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return InkWell(
      onTap: onTap,
      onTapDown: onTapDown == null ? null : (_) => onTapDown!(),
      borderRadius: BorderRadius.circular(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: LibraryCover(
              url: coverUrl,
              filePath: coverPath,
              radius: 18,
              icon: Icons.queue_music_rounded,
              neutralFallback: true,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w600,
              color: scheme.onSurface,
            ),
          ),
          const SizedBox(height: 2),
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
    );
  }
}

/// 网络 / 本地 / 灰底图标兜底封面。
class LibraryCover extends StatelessWidget {
  const LibraryCover({
    super.key,
    this.url,
    this.filePath,
    required this.radius,
    this.icon = Icons.music_note_rounded,
    this.neutralFallback = false,
  });

  final String? url;

  /// 用户从相册选择的本地封面文件。
  final String? filePath;
  final double radius;
  final IconData icon;

  /// 无封面时是否使用中性灰底 + 图标，而非主题渐变。
  ///
  /// 歌单等集合类封面使用灰底，避免空封面呈现过多色彩。
  final bool neutralFallback;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final cover = url;
    final local = filePath;
    final fallback = neutralFallback
        ? LayoutBuilder(
            builder: (context, constraints) {
              final side = constraints.biggest.shortestSide;
              final iconSize = (side * 0.36).clamp(16.0, 44.0);
              return ColoredBox(
                color: scheme.surfaceContainerHighest,
                child: Center(
                  child: Icon(
                    icon,
                    size: iconSize,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              );
            },
          )
        : SongCoverFallback(icon: icon);

    final Widget content;
    if (local != null && local.isNotEmpty) {
      content = Image.file(
        File(local),
        fit: BoxFit.cover,
        cacheWidth: 480,
        errorBuilder: (context, error, stackTrace) => fallback,
      );
    } else if (cover != null && cover.isNotEmpty) {
      content = CachedNetworkImage(
        imageUrl: cover,
        httpHeaders: coverImageHeaders,
        fit: BoxFit.cover,
        memCacheWidth: 240,
        fadeInDuration: const Duration(milliseconds: 150),
        placeholder: (context, url) =>
            ColoredBox(color: scheme.surfaceContainerHighest),
        errorWidget: (context, url, error) => fallback,
      );
    } else {
      content = fallback;
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      // 强制撑满父级给出的空间：父级只给松约束时，Image 会按图片自身
      // 宽高比定尺寸，导致非 1:1 封面撑不满方形占位区。
      child: SizedBox.expand(child: content),
    );
  }
}
