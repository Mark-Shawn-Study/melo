import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import '../../../core/network/http_headers.dart';
import '../../../shared/haptics/app_haptics.dart';
import '../../../shared/widgets/cover_art.dart';
import '../queue_models.dart';
import 'playing_eq_icon.dart';

/// 队列中的一行：当前曲高亮、左滑移除、可选的拖拽手柄。
class QueueEntryTile extends StatefulWidget {
  const QueueEntryTile({
    super.key,
    required this.entry,
    required this.isCurrent,
    required this.isPlaying,
    required this.isLoading,
    required this.canRemove,
    required this.onTap,
    required this.onRemove,
    this.dragHandle,
  });

  final QueueEntry entry;
  final bool isCurrent;
  final bool isPlaying;
  final bool isLoading;

  /// 只有当前曲之后的项才允许左滑移除。
  final bool canRemove;

  final VoidCallback onTap;
  final VoidCallback onRemove;
  final Widget? dragHandle;

  @override
  State<QueueEntryTile> createState() => _QueueEntryTileState();
}

class _QueueEntryTileState extends State<QueueEntryTile>
    with SingleTickerProviderStateMixin {
  static const _tensionThreshold = 60.0;
  static const _tensionVisualMax = 20.0;
  static const _dismissRatio = 0.40;
  static const _rowHeight = 72.0;

  late final AnimationController _offset = AnimationController.unbounded(
    vsync: this,
  );

  var _dragging = false;
  var _freeDrag = false;
  var _inDismissZone = false;
  var _accumulatedDrag = 0.0;
  var _rowWidth = 0.0;

  @override
  void dispose() {
    _offset.dispose();
    super.dispose();
  }

  bool get _canTap => !_dragging && _offset.value.abs() < 0.5;

  void _handleTap() {
    if (!_canTap) {
      return;
    }
    AppHaptics.selectionClick();
    widget.onTap();
  }

  void _onDragStart(DragStartDetails details) {
    if (!widget.canRemove) {
      return;
    }
    _offset.stop();
    _dragging = true;
    _freeDrag = false;
    _inDismissZone = false;
    _accumulatedDrag = 0;
    setState(() {});
  }

  void _onDragUpdate(DragUpdateDetails details) {
    if (!_dragging || !widget.canRemove) {
      return;
    }

    _accumulatedDrag += details.delta.dx;
    if (_accumulatedDrag > 0) {
      _accumulatedDrag = 0;
      _offset.value = 0;
      return;
    }

    if (!_freeDrag) {
      if (_accumulatedDrag.abs() < _tensionThreshold) {
        final fraction = (_accumulatedDrag.abs() / _tensionThreshold).clamp(
          0.0,
          1.0,
        );
        _offset.value = -_tensionVisualMax * fraction;
      } else {
        _freeDrag = true;
        AppHaptics.mediumImpact();
        _offset.value = _accumulatedDrag;
      }
      return;
    }

    final nowInZone = _accumulatedDrag.abs() > _rowWidth * _dismissRatio;
    if (nowInZone != _inDismissZone) {
      _inDismissZone = nowInZone;
      AppHaptics.mediumImpact();
      setState(() {});
    }
    _offset.value = _accumulatedDrag;
  }

  void _onDragEnd(DragEndDetails details) {
    if (!_dragging) {
      return;
    }
    _dragging = false;

    final width = _rowWidth;
    final velocity = details.primaryVelocity ?? 0;
    final shouldDismiss =
        width > 0 && _accumulatedDrag.abs() > width * _dismissRatio;

    if (shouldDismiss) {
      AppHaptics.mediumImpact();
      setState(() {});
      _offset
          .animateTo(
            -width,
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeInCubic,
          )
          .whenComplete(() {
            if (!mounted) {
              return;
            }
            widget.onRemove();
            if (!mounted) {
              return;
            }
            _resetSwipe(animate: false);
          });
      return;
    }

    _inDismissZone = false;
    _freeDrag = false;
    _accumulatedDrag = 0;
    setState(() {});
    _offset.animateWith(
      SpringSimulation(
        const SpringDescription(mass: 1, stiffness: 500, damping: 30),
        _offset.value,
        0,
        velocity,
      ),
    );
  }

  void _onDragCancel() {
    if (!_dragging) {
      return;
    }
    _dragging = false;
    _resetSwipe();
  }

  void _resetSwipe({bool animate = true}) {
    _inDismissZone = false;
    _freeDrag = false;
    _accumulatedDrag = 0;
    if (animate && _offset.value != 0) {
      _offset.animateTo(
        0,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
    } else {
      _offset.value = 0;
    }
    if (mounted) {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final current = widget.isCurrent;

    return LayoutBuilder(
      builder: (context, constraints) {
        _rowWidth = constraints.maxWidth;
        return AnimatedBuilder(
          animation: _offset,
          builder: (context, child) {
            final offset = _offset.value.clamp(-constraints.maxWidth, 0.0);
            final reveal = (-offset).clamp(0.0, constraints.maxWidth);
            final revealWidth = math.min(reveal, constraints.maxWidth * 0.6);
            final revealProgress = (reveal / 56).clamp(0.0, 1.0);

            return Stack(
              children: [
                if (revealWidth > 0)
                  Positioned(
                    top: 0,
                    bottom: 0,
                    right: 0,
                    width: revealWidth,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: _inDismissZone
                            ? scheme.errorContainer
                            : scheme.errorContainer.withValues(alpha: 0.82),
                        borderRadius: BorderRadius.circular(36),
                      ),
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: Padding(
                          padding: const EdgeInsets.only(right: 16),
                          child: Opacity(
                            opacity: revealProgress,
                            child: Icon(
                              Icons.close_rounded,
                              size: 20,
                              color: scheme.onErrorContainer,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                Transform.translate(offset: Offset(offset, 0), child: child),
              ],
            );
          },
          child: _buildCard(context, current),
        );
      },
    );
  }

  Widget _buildCard(BuildContext context, bool current) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final song = widget.entry.song;
    final radius = current ? 36.0 : 22.0;
    final coverRadius = current ? 21.0 : 10.0;
    final titleColor = current ? scheme.primary : scheme.onSurface;
    final subtitleColor = current
        ? scheme.primary.withValues(alpha: 0.8)
        : scheme.onSurfaceVariant;

    final Widget trailing;
    if (current) {
      trailing = widget.isLoading
          ? SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: scheme.primary,
              ),
            )
          : PlayingEqIcon(playing: widget.isPlaying, color: scheme.primary);
    } else {
      trailing = const SizedBox.shrink();
    }

    return AnimatedContainer(
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
      height: _rowHeight,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: current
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
          onTap: _handleTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Row(
              children: [
                if (widget.dragHandle != null)
                  SizedBox(width: 40, height: 40, child: widget.dragHandle),
                Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onHorizontalDragStart: widget.canRemove
                        ? _onDragStart
                        : null,
                    onHorizontalDragUpdate: widget.canRemove
                        ? _onDragUpdate
                        : null,
                    onHorizontalDragEnd: widget.canRemove ? _onDragEnd : null,
                    onHorizontalDragCancel: widget.canRemove
                        ? _onDragCancel
                        : null,
                    child: Row(
                      children: [
                        const SizedBox(width: 4),
                        AnimatedContainer(
                          width: 42,
                          height: 42,
                          duration: const Duration(milliseconds: 240),
                          curve: Curves.easeOutCubic,
                          clipBehavior: Clip.antiAlias,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(coverRadius),
                          ),
                          child: _QueueCover(url: song.coverUrl),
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
                                    (theme.textTheme.bodyLarge ??
                                            const TextStyle())
                                        .copyWith(
                                          fontWeight: current
                                              ? FontWeight.w700
                                              : FontWeight.w600,
                                          color: titleColor,
                                        ),
                                child: Text(
                                  song.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                song.artist,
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
                        trailing,
                        const SizedBox(width: 12),
                      ],
                    ),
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

class _QueueCover extends StatelessWidget {
  const _QueueCover({this.url});

  final String? url;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fallback = const SongCoverFallback();

    final imageUrl = url;
    if (imageUrl == null || imageUrl.isEmpty) {
      return fallback;
    }

    return CachedNetworkImage(
      imageUrl: imageUrl,
      httpHeaders: coverImageHeaders,
      fit: BoxFit.cover,
      memCacheWidth: 132,
      fadeInDuration: const Duration(milliseconds: 150),
      placeholder: (context, url) =>
          ColoredBox(color: scheme.surfaceContainerHighest),
      errorWidget: (context, url, error) => fallback,
    );
  }
}
