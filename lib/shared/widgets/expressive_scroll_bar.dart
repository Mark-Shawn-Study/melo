import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

/// Material 3 expressive 滚动指示器。
///
/// 移植自 PixelPlayer 的 `ExpressiveScrollBar`：
/// - 未交互时收窄为细线，按下或拖动时展开成胶囊；
/// - 胶囊内显示上下箭头，拖动时跟随手指并直接滚动列表；
/// - 可选的圆形索引标签显示在胶囊左侧；
/// - 轨道在胶囊上下留出间隙，胶囊左侧全圆角、右侧小圆角。
class ExpressiveScrollBar extends StatefulWidget {
  const ExpressiveScrollBar({
    super.key,
    required this.controller,
    this.itemExtent,
    this.itemCount,
    this.minHeight = 48,
    this.thickness = 8,
    this.indicatorExpandedWidth = 24,
    this.indicatorExpandedWidthBoost = 4,
    this.indicatorRightCornerRadius = 6,
    this.paddingEnd = 4,
    this.trackGap = 8,
    this.dragLabelProvider,
    this.dragLabelSize = 40,
    this.dragLabelGap = 10,
    this.onScrollableChanged,
  });

  final ScrollController controller;

  /// 固定行高，用于把拖动进度换算成索引；为 null 时退化为按比例估算。
  final double? itemExtent;
  final int? itemCount;

  final double minHeight;
  final double thickness;
  final double indicatorExpandedWidth;
  final double indicatorExpandedWidthBoost;
  final double indicatorRightCornerRadius;
  final double paddingEnd;
  final double trackGap;

  /// 拖动时根据索引返回标签文字；返回 null 或空串时不显示标签。
  final String? Function(int index)? dragLabelProvider;
  final double dragLabelSize;
  final double dragLabelGap;

  /// 列表是否可滚动发生变化时通知父级，用于给列表右侧预留空间。
  final ValueChanged<bool>? onScrollableChanged;

  double get expandedWidth =>
      math.max(thickness, indicatorExpandedWidth + indicatorExpandedWidthBoost);

  @override
  State<ExpressiveScrollBar> createState() => _ExpressiveScrollBarState();
}

class _ExpressiveScrollBarState extends State<ExpressiveScrollBar>
    with TickerProviderStateMixin {
  late final AnimationController _interaction = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 200),
  );
  late final AnimationController _displayProgress = AnimationController(
    vsync: this,
    lowerBound: 0,
    upperBound: 1,
  );

  var _canScroll = false;
  var _pressed = false;
  var _dragging = false;
  var _showLabel = false;
  var _hasProgressInitialized = false;
  var _lastReportedScrollable = false;

  double? _dragProgress;
  double _grabOffset = 0;
  double _availableHeight = 0;
  String? _labelText;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncProgress());
  }

  @override
  void didUpdateWidget(covariant ExpressiveScrollBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onScroll);
      widget.controller.addListener(_onScroll);
      _hasProgressInitialized = false;
    }
    if (oldWidget.controller != widget.controller ||
        oldWidget.itemCount != widget.itemCount ||
        oldWidget.itemExtent != widget.itemExtent) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _syncProgress());
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onScroll);
    _interaction.dispose();
    _displayProgress.dispose();
    super.dispose();
  }

  double get _thumbTravel => math.max(1.0, _availableHeight - widget.minHeight);

  void _onScroll() => _syncProgress();

  void _syncProgress() {
    if (!mounted) {
      return;
    }
    final controller = widget.controller;
    if (!controller.hasClients) {
      _updateCanScroll(false);
      return;
    }
    final position = controller.position;
    if (!position.hasContentDimensions) {
      return;
    }

    final maxExtent = position.maxScrollExtent;
    final canScroll = maxExtent > 0.5;
    _updateCanScroll(canScroll);
    if (!canScroll) {
      _hasProgressInitialized = false;
      return;
    }
    if (_dragging) {
      return;
    }

    final target = (position.pixels / maxExtent).clamp(0.0, 1.0);
    if (!_hasProgressInitialized) {
      _displayProgress.value = target;
      _hasProgressInitialized = true;
      return;
    }

    final deltaPx = (target - _displayProgress.value).abs() * _thumbTravel;
    if (position.isScrollingNotifier.value || deltaPx < 10) {
      _displayProgress.value = target;
    } else {
      _displayProgress.animateTo(
        target,
        duration: const Duration(milliseconds: 70),
        curve: Curves.fastOutSlowIn,
      );
    }
  }

  void _updateCanScroll(bool value) {
    if (_canScroll == value) {
      return;
    }
    setState(() {
      _canScroll = value;
      if (!value) {
        _pressed = false;
        _dragging = false;
        _showLabel = false;
        _interaction.value = 0;
      }
    });
    if (_lastReportedScrollable != value) {
      _lastReportedScrollable = value;
      widget.onScrollableChanged?.call(value);
    }
  }

  void _syncInteraction() {
    if (_pressed || _dragging) {
      _interaction.forward();
    } else {
      _interaction.reverse();
    }
  }

  void _setPressed(bool value) {
    if (_pressed == value) {
      return;
    }
    _pressed = value;
    _syncInteraction();
  }

  void _setDragging(bool value) {
    if (_dragging == value) {
      return;
    }
    setState(() => _dragging = value);
    _syncInteraction();
  }

  void _onTapDown(TapDownDetails details) => _setPressed(true);

  void _onTapUp(TapUpDetails details) => _setPressed(false);

  void _onTapCancel() => _setPressed(false);

  void _onDragStart(DragStartDetails details) {
    final position = widget.controller.hasClients
        ? widget.controller.position
        : null;
    if (position == null || position.maxScrollExtent <= 0) {
      return;
    }

    _setPressed(false);
    _setDragging(true);

    final thumbTop = _displayProgress.value * _thumbTravel;
    final y = details.localPosition.dy;
    final isOnThumb = y >= thumbTop && y <= thumbTop + widget.minHeight;

    if (isOnThumb) {
      _grabOffset = y - thumbTop;
      _dragProgress = _displayProgress.value;
      _updateDragLabel(_dragProgress!);
      return;
    }

    _grabOffset = widget.minHeight / 2;
    _applyDrag(y, position);
  }

  void _onDragUpdate(DragUpdateDetails details) {
    if (!_dragging) {
      return;
    }
    final position = widget.controller.hasClients
        ? widget.controller.position
        : null;
    if (position == null) {
      return;
    }
    _applyDrag(details.localPosition.dy, position);
  }

  void _applyDrag(double y, ScrollPosition position) {
    final progress = ((y - _grabOffset) / _thumbTravel).clamp(0.0, 1.0);
    _dragProgress = progress;
    _displayProgress.value = progress;

    final maxExtent = position.maxScrollExtent;
    position.jumpTo((progress * maxExtent).clamp(0.0, maxExtent));
    _updateDragLabel(progress);
  }

  void _onDragEnd(DragEndDetails details) => _endDrag();

  void _onDragCancel() => _endDrag();

  void _endDrag() {
    if (!_dragging) {
      return;
    }
    _setDragging(false);
    _dragProgress = null;
    if (_showLabel) {
      setState(() => _showLabel = false);
    }
  }

  void _updateDragLabel(double progress) {
    final provider = widget.dragLabelProvider;
    final count = widget.itemCount ?? 0;
    if (provider == null || count <= 0) {
      if (_showLabel) {
        setState(() => _showLabel = false);
      }
      return;
    }

    final label = provider(_indexForProgress(progress))?.trim();
    final nextText = label == null || label.isEmpty ? null : label;
    final nextShow = nextText != null;
    if (_labelText == nextText && _showLabel == nextShow) {
      return;
    }

    setState(() {
      if (nextText != null) {
        _labelText = nextText;
      }
      _showLabel = nextShow;
    });
  }

  int _indexForProgress(double progress) {
    final count = widget.itemCount ?? 0;
    if (count <= 1) {
      return 0;
    }
    if (progress >= 1) {
      return count - 1;
    }
    final maxIndex = _maxScrollIndex;
    return (progress * maxIndex).floor().clamp(0, count - 1);
  }

  int get _maxScrollIndex {
    final count = widget.itemCount ?? 0;
    final extent = widget.itemExtent;
    if (count <= 1) {
      return 1;
    }
    if (extent != null &&
        extent > 0 &&
        widget.controller.hasClients &&
        widget.controller.position.hasContentDimensions) {
      final maxExtent = widget.controller.position.maxScrollExtent;
      return (maxExtent / extent).ceil().clamp(1, count - 1);
    }
    return math.max(1, count - 1);
  }

  @override
  Widget build(BuildContext context) {
    if (!_canScroll) {
      return const SizedBox.shrink();
    }

    final scheme = Theme.of(context).colorScheme;
    final expandedWidth = widget.expandedWidth;

    return SizedBox(
      width: expandedWidth + widget.paddingEnd,
      child: LayoutBuilder(
        builder: (context, constraints) {
          _availableHeight = constraints.maxHeight;

          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: _onTapDown,
            onTapUp: _onTapUp,
            onTapCancel: _onTapCancel,
            onVerticalDragStart: _onDragStart,
            onVerticalDragUpdate: _onDragUpdate,
            onVerticalDragEnd: _onDragEnd,
            onVerticalDragCancel: _onDragCancel,
            child: AnimatedBuilder(
              animation: Listenable.merge([_interaction, _displayProgress]),
              builder: (context, child) {
                final interaction = _interaction.value;
                final width = lerpDouble(
                  widget.thickness,
                  expandedWidth,
                  interaction,
                )!;
                final progress = _displayProgress.value;
                final thumbTop = progress * _thumbTravel;
                const iconSize = 24.0;

                return Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned.fill(
                      child: CustomPaint(
                        painter: _ExpressiveScrollBarPainter(
                          progress: progress,
                          interaction: interaction,
                          thickness: widget.thickness,
                          expandedWidth: expandedWidth,
                          minHeight: widget.minHeight,
                          paddingEnd: widget.paddingEnd,
                          trackGap: widget.trackGap,
                          rightCornerRadius: widget.indicatorRightCornerRadius,
                          trackColor: scheme.secondaryContainer,
                          thumbColor: scheme.primary,
                        ),
                      ),
                    ),
                    if (interaction > 0)
                      Positioned(
                        top: thumbTop + (widget.minHeight - iconSize) / 2,
                        right: widget.paddingEnd + width / 2 - iconSize / 2,
                        width: iconSize,
                        height: iconSize,
                        child: Opacity(
                          opacity: interaction,
                          child: Transform.scale(
                            scale: interaction,
                            child: Icon(
                              Icons.unfold_more_rounded,
                              size: iconSize,
                              color: scheme.onPrimary,
                            ),
                          ),
                        ),
                      ),
                    if (widget.dragLabelProvider != null && _labelText != null)
                      Positioned(
                        top:
                            thumbTop +
                            (widget.minHeight - widget.dragLabelSize) / 2,
                        right: widget.paddingEnd + width + widget.dragLabelGap,
                        width: widget.dragLabelSize,
                        height: widget.dragLabelSize,
                        child: IgnorePointer(
                          child: AnimatedOpacity(
                            duration: const Duration(milliseconds: 180),
                            curve: Curves.fastOutSlowIn,
                            opacity: _showLabel ? 1 : 0,
                            child: AnimatedScale(
                              duration: const Duration(milliseconds: 180),
                              curve: Curves.fastOutSlowIn,
                              scale: _showLabel ? 1 : 0.82,
                              child: AnimatedSlide(
                                duration: const Duration(milliseconds: 180),
                                curve: Curves.fastOutSlowIn,
                                offset: _showLabel
                                    ? Offset.zero
                                    : const Offset(-0.2, 0),
                                child: Material(
                                  color: scheme.secondaryContainer,
                                  elevation: 3,
                                  shape: const CircleBorder(),
                                  child: Center(
                                    child: Text(
                                      _labelText ?? '',
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleLarge
                                          ?.copyWith(
                                            fontWeight: FontWeight.bold,
                                            color: scheme.onSecondaryContainer,
                                          ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          );
        },
      ),
    );
  }
}

class _ExpressiveScrollBarPainter extends CustomPainter {
  const _ExpressiveScrollBarPainter({
    required this.progress,
    required this.interaction,
    required this.thickness,
    required this.expandedWidth,
    required this.minHeight,
    required this.paddingEnd,
    required this.trackGap,
    required this.rightCornerRadius,
    required this.trackColor,
    required this.thumbColor,
  });

  final double progress;
  final double interaction;
  final double thickness;
  final double expandedWidth;
  final double minHeight;
  final double paddingEnd;
  final double trackGap;
  final double rightCornerRadius;
  final Color trackColor;
  final Color thumbColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) {
      return;
    }

    final travel = math.max(1.0, size.height - minHeight);
    final thumbTop = progress * travel;
    final width =
        lerpDouble(thickness, expandedWidth, interaction) ?? thickness;
    final rightAnchor = size.width - paddingEnd;
    final trackX = rightAnchor - thickness / 2;

    final trackPaint = Paint()
      ..color = trackColor
      ..strokeWidth = thickness
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    if (thumbTop > trackGap) {
      canvas.drawLine(
        Offset(trackX, 0),
        Offset(trackX, thumbTop - trackGap),
        trackPaint,
      );
    }
    if (thumbTop + minHeight + trackGap < size.height) {
      canvas.drawLine(
        Offset(trackX, thumbTop + minHeight + trackGap),
        Offset(trackX, size.height),
        trackPaint,
      );
    }

    final leftRadius = width / 2;
    final maxRightRadius = math.min(width / 2, minHeight / 2);
    final resolvedRightRadius = rightCornerRadius
        .clamp(0.0, maxRightRadius)
        .toDouble();
    final rect = Rect.fromLTWH(rightAnchor - width, thumbTop, width, minHeight);
    final rrect = RRect.fromRectAndCorners(
      rect,
      topLeft: Radius.circular(leftRadius),
      bottomLeft: Radius.circular(leftRadius),
      topRight: Radius.circular(resolvedRightRadius),
      bottomRight: Radius.circular(resolvedRightRadius),
    );

    canvas.drawRRect(rrect, Paint()..color = thumbColor);
  }

  @override
  bool shouldRepaint(covariant _ExpressiveScrollBarPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.interaction != interaction ||
        oldDelegate.thickness != thickness ||
        oldDelegate.expandedWidth != expandedWidth ||
        oldDelegate.minHeight != minHeight ||
        oldDelegate.paddingEnd != paddingEnd ||
        oldDelegate.trackGap != trackGap ||
        oldDelegate.rightCornerRadius != rightCornerRadius ||
        oldDelegate.trackColor != trackColor ||
        oldDelegate.thumbColor != thumbColor;
  }
}
