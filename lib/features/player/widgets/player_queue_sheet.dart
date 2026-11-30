import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import 'queue_sheet_content.dart';

/// 播放页内的全屏队列抽屉。
///
/// 使用与 PixelPlayer 一致的交互：从底部弹簧滑入、头部下拉关闭、
/// 拖动过程中实时更新遮罩与播放页缩放。
class PlayerQueueSheet extends StatefulWidget {
  const PlayerQueueSheet({
    super.key,
    required this.open,
    required this.progress,
    required this.onRequestClose,
  });

  final bool open;

  /// 0 收起，1 展开；供播放页做轻微缩放。
  final ValueNotifier<double> progress;

  final VoidCallback onRequestClose;

  @override
  State<PlayerQueueSheet> createState() => _PlayerQueueSheetState();
}

class _PlayerQueueSheetState extends State<PlayerQueueSheet>
    with SingleTickerProviderStateMixin {
  static final _spring = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 240,
    ratio: 0.86,
  );

  late final AnimationController _controller = AnimationController(
    vsync: this,
    lowerBound: 0,
    upperBound: 1,
  );

  var _visible = false;
  var _dragStartValue = 0.0;
  var _dragging = false;

  @override
  void initState() {
    super.initState();
    _visible = widget.open;
    _controller.value = widget.open ? 1 : 0;
    _controller.addListener(_syncProgress);
    _controller.addStatusListener(_handleStatus);
    widget.progress.value = _controller.value;
  }

  @override
  void didUpdateWidget(covariant PlayerQueueSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.progress != widget.progress) {
      widget.progress.value = _controller.value;
    }
    if (widget.open == oldWidget.open) {
      return;
    }

    if (widget.open) {
      setState(() {
        _visible = true;
      });
      _animateTo(1);
    } else {
      _animateTo(0);
    }
  }

  @override
  void dispose() {
    _controller
      ..removeListener(_syncProgress)
      ..removeStatusListener(_handleStatus)
      ..dispose();
    super.dispose();
  }

  void _syncProgress() {
    widget.progress.value = _controller.value;
  }

  void _handleStatus(AnimationStatus status) {
    if (status == AnimationStatus.dismissed && !widget.open) {
      if (mounted) {
        setState(() {
          _visible = false;
        });
      }
    }
  }

  void _animateTo(double target) {
    _controller.stop();
    final future = _controller.animateWith(
      SpringSimulation(_spring, _controller.value, target, 0),
    );
    if (target == 0) {
      future.whenComplete(() {
        if (!mounted || widget.open || _controller.value > 0.001) {
          return;
        }
        setState(() => _visible = false);
      });
    }
  }

  void _onDragStart() {
    _controller.stop();
    _dragStartValue = _controller.value;
    _dragging = true;
  }

  void _onDragUpdate(double dy) {
    if (!_dragging) {
      return;
    }
    final height = MediaQuery.sizeOf(context).height;
    if (height <= 0) {
      return;
    }
    _controller.value = (_controller.value - dy / height)
        .clamp(0.0, 1.0)
        .toDouble();
  }

  void _onDragEnd(double velocityY) {
    if (!_dragging) {
      return;
    }
    _dragging = false;

    final height = MediaQuery.sizeOf(context).height;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final thresholdPx = (height * 0.05)
        .clamp(14.0 * dpr, 56.0 * dpr)
        .toDouble();
    final threshold = height <= 0 ? 0.0 : thresholdPx / height;
    final traveled = _dragStartValue - _controller.value;

    final fastDown = velocityY > 450;
    final fastUp = velocityY < -520 && traveled < -threshold * 0.35;
    final committedDown = traveled > threshold;
    final committedUp = traveled < -threshold;

    final bool shouldClose;
    if (fastDown || committedDown) {
      shouldClose = true;
    } else if (fastUp || committedUp) {
      shouldClose = false;
    } else {
      shouldClose = _controller.value < 0.5;
    }

    if (shouldClose) {
      widget.onRequestClose();
    } else {
      _animateTo(1);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_visible) {
      return const SizedBox.shrink();
    }

    final height = MediaQuery.sizeOf(context).height;
    final scheme = Theme.of(context).colorScheme;

    return AnimatedBuilder(
      animation: _controller,
      child: Material(
        elevation: 12,
        color: scheme.surfaceContainer,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
        clipBehavior: Clip.antiAlias,
        child: QueueSheetContent(
          onSheetDragStart: _onDragStart,
          onSheetDragUpdate: _onDragUpdate,
          onSheetDragEnd: _onDragEnd,
        ),
      ),
      builder: (context, child) {
        final progress = _controller.value;
        if (progress <= 0 && !widget.open) {
          return const SizedBox.shrink();
        }

        return Stack(
          children: [
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: widget.onRequestClose,
                child: ColoredBox(
                  color: Colors.black.withValues(alpha: 0.45 * progress),
                ),
              ),
            ),
            Positioned.fill(
              child: Transform.translate(
                offset: Offset(0, (1 - progress) * height),
                child: child,
              ),
            ),
          ],
        );
      },
    );
  }
}
