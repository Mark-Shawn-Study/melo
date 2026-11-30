import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/haptics/app_haptics.dart';
import '../../settings/settings_controller.dart';
import '../data/playback_quality.dart';
import '../player_controller.dart';

/// 播放音质抽屉：点击播放页进度条下方的音质标签后打开。
Future<void> showPlaybackQualitySheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) => const _PlaybackQualitySheet(),
  );
}

class _PlaybackQualitySheet extends ConsumerWidget {
  const _PlaybackQualitySheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final selected = ref.watch(playbackQualityProvider);
    final player = ref.read(playerControllerProvider.notifier);
    final track = ref.watch(
      playerControllerProvider.select((state) => state.track),
    );
    final sizes = PlaybackQuality.sizesFromExtras(track?.extras ?? const {});

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '播放音质',
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '切换后立即生效，并从当前进度继续播放',
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 16),
            for (final (index, quality) in PlaybackQuality.values.indexed) ...[
              if (index > 0) const SizedBox(height: 8),
              _QualityOption(
                quality: quality,
                sizeBytes: sizes[quality],
                selected: quality == selected,
                onTap: () {
                  AppHaptics.selectionClick();
                  final messenger = ScaffoldMessenger.of(context);
                  Navigator.of(context).pop();
                  unawaited(
                    player.changeQuality(quality).then((switched) {
                      if (switched) {
                        return;
                      }
                      messenger
                        ..hideCurrentSnackBar()
                        ..showSnackBar(
                          const SnackBar(
                            content: Text('音质切换失败，继续使用当前音质'),
                            behavior: SnackBarBehavior.floating,
                          ),
                        );
                    }),
                  );
                },
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _QualityOption extends StatelessWidget {
  const _QualityOption({
    required this.quality,
    required this.sizeBytes,
    required this.selected,
    required this.onTap,
  });

  final PlaybackQuality quality;
  final int? sizeBytes;
  final bool selected;
  final VoidCallback onTap;

  static String _descriptionOf(PlaybackQuality quality, int? sizeBytes) {
    final size = sizeBytes == null ? null : formatAudioSize(sizeBytes);
    return switch (quality) {
      PlaybackQuality.standard =>
        size == null ? '128 kbps · 更省流量' : '128 kbps · $size',
      PlaybackQuality.high =>
        size == null ? '320 kbps · 细节更清晰' : '320 kbps · $size',
      PlaybackQuality.lossless =>
        size == null ? 'FLAC · 完整保留音频细节' : 'FLAC · $size',
    };
  }

  static IconData _iconOf(PlaybackQuality quality) => switch (quality) {
    PlaybackQuality.standard => Icons.graphic_eq_rounded,
    PlaybackQuality.high => Icons.equalizer_rounded,
    PlaybackQuality.lossless => Icons.hd_rounded,
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final foreground = selected ? scheme.onPrimaryContainer : scheme.onSurface;
    final secondary = selected
        ? scheme.onPrimaryContainer.withValues(alpha: 0.7)
        : scheme.onSurfaceVariant;

    return Material(
      color: selected ? scheme.primaryContainer : scheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 12),
          child: Row(
            children: [
              Icon(_iconOf(quality), size: 22, color: secondary),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      quality.label,
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: foreground,
                        fontWeight: selected
                            ? FontWeight.w700
                            : FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _descriptionOf(quality, sizeBytes),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: secondary,
                      ),
                    ),
                  ],
                ),
              ),
              if (selected)
                Icon(Icons.check_rounded, size: 22, color: foreground),
            ],
          ),
        ),
      ),
    );
  }
}
