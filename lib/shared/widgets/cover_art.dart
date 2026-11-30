import 'package:flutter/material.dart';

/// 歌曲无封面时的统一占位：主题色背景 + 音符图标。
///
/// 样式与迷你播放器无歌曲时的封面区域保持一致。
class SongCoverFallback extends StatelessWidget {
  const SongCoverFallback({super.key, this.icon = Icons.music_note_rounded});

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return LayoutBuilder(
      builder: (context, constraints) {
        final side = constraints.biggest.shortestSide;
        final iconSize = side.isFinite ? (side * 0.38).clamp(14.0, 44.0) : 24.0;
        return ColoredBox(
          color: scheme.primaryContainer,
          child: Center(
            child: Icon(icon, size: iconSize, color: scheme.onPrimaryContainer),
          ),
        );
      },
    );
  }
}

/// 固定尺寸的歌曲占位封面。
class CoverArt extends StatelessWidget {
  const CoverArt({
    super.key,
    required this.size,
    this.radius = 12,
    this.icon = Icons.music_note_rounded,
  });

  final double size;
  final double radius;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: SongCoverFallback(icon: icon),
      ),
    );
  }
}
