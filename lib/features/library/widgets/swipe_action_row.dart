import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import '../../../shared/haptics/app_haptics.dart';

/// 通用「左滑移除」容器，供收藏列表与歌单详情复用。
///
/// 手势与队列行一致：60dp 张力区（视觉最多 20dp）→ 触感进入自由拖拽 →
/// 越过 40% 行宽为提交区（再触感）→ 松手飞出或弹簧回弹。
class SwipeActionRow extends StatefulWidget {
  const SwipeActionRow({
    super.key,
    required this.child,
    required this.onRemove,
    this.enabled = true,
    this.borderRadius = 16,
  });

  final Widget child;
  final VoidCallback onRemove;
  final bool enabled;
  final double borderRadius;

  @override
  State<SwipeActionRow> createState() => _SwipeActionRowState();
}

class _SwipeActionRowState extends State<SwipeActionRow>
    with SingleTickerProviderStateMixin {
  static const _tensionThreshold = 60.0;
  static const _tensionVisualMax = 20.0;
  static const _dismissRatio = 0.40;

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

  void _onDragStart(DragStartDetails details) {
    _offset.stop();
    _dragging = true;
    _freeDrag = false;
    _inDismissZone = false;
    _accumulatedDrag = 0;
    setState(() {});
  }

  void _onDragUpdate(DragUpdateDetails details) {
    if (!_dragging) {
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
    final scheme = Theme.of(context).colorScheme;

    return LayoutBuilder(
      builder: (context, constraints) {
        _rowWidth = constraints.maxWidth;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragStart: widget.enabled ? _onDragStart : null,
          onHorizontalDragUpdate: widget.enabled ? _onDragUpdate : null,
          onHorizontalDragEnd: widget.enabled ? _onDragEnd : null,
          onHorizontalDragCancel: widget.enabled ? _onDragCancel : null,
          child: AnimatedBuilder(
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
                          borderRadius: BorderRadius.circular(
                            widget.borderRadius,
                          ),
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
                  Transform.translate(
                    offset: Offset(offset, 0),
                    child: IgnorePointer(
                      ignoring: _dragging || offset.abs() > 0.5,
                      child: child,
                    ),
                  ),
                ],
              );
            },
            child: widget.child,
          ),
        );
      },
    );
  }
}
