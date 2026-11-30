import 'package:flutter/material.dart';

/// 胶囊分段：轨道内跟手拖拽滑块，松手吸附到最近的分段。
class SegmentedTabs extends StatefulWidget {
  const SegmentedTabs({
    super.key,
    required this.labels,
    required this.selectedIndex,
    required this.onSelected,
  });

  final List<String> labels;
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  @override
  State<SegmentedTabs> createState() => _SegmentedTabsState();
}

class _SegmentedTabsState extends State<SegmentedTabs>
    with SingleTickerProviderStateMixin {
  static const double _height = 44;
  static const double _inset = 4;
  static const Duration _settleDuration = Duration(milliseconds: 260);

  late final AnimationController _position = AnimationController(
    vsync: this,
    value: widget.selectedIndex.toDouble(),
    lowerBound: 0,
    upperBound: (widget.labels.length - 1).toDouble(),
    duration: _settleDuration,
  );

  @override
  void didUpdateWidget(covariant SegmentedTabs oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedIndex != widget.selectedIndex) {
      _position.animateTo(
        widget.selectedIndex.toDouble(),
        duration: _settleDuration,
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  void dispose() {
    _position.dispose();
    super.dispose();
  }

  void _handleTap(int index) {
    if (index != widget.selectedIndex) {
      widget.onSelected(index);
    }
    _position.animateTo(
      index.toDouble(),
      duration: _settleDuration,
      curve: Curves.easeOutCubic,
    );
  }

  void _handleDragEnd(DragEndDetails details, double segmentWidth) {
    final velocity = details.primaryVelocity ?? 0;
    final projected = _position.value + velocity / segmentWidth * 0.12;
    final target = projected.round().clamp(0, widget.labels.length - 1);
    _position.animateTo(
      target.toDouble(),
      duration: _settleDuration,
      curve: Curves.easeOutCubic,
    );
    if (target != widget.selectedIndex) {
      widget.onSelected(target);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return SizedBox(
      height: _height,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final segmentWidth =
              (constraints.maxWidth - _inset * 2) / widget.labels.length;

          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onHorizontalDragStart: (_) => _position.stop(),
            onHorizontalDragUpdate: (details) {
              _position.value =
                  (_position.value + details.delta.dx / segmentWidth).clamp(
                    0.0,
                    (widget.labels.length - 1).toDouble(),
                  );
            },
            onHorizontalDragEnd: (details) =>
                _handleDragEnd(details, segmentWidth),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(999),
              ),
              child: AnimatedBuilder(
                animation: _position,
                builder: (context, child) => Stack(
                  children: [
                    Positioned(
                      left: _inset + _position.value * segmentWidth,
                      top: _inset,
                      width: segmentWidth,
                      height: _height - _inset * 2,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: scheme.primaryContainer,
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                    ),
                    Positioned.fill(child: child!),
                  ],
                ),
                child: Row(
                  children: [
                    for (var index = 0; index < widget.labels.length; index++)
                      Expanded(
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => _handleTap(index),
                          child: Center(
                            child: AnimatedDefaultTextStyle(
                              duration: const Duration(milliseconds: 200),
                              curve: Curves.easeOutCubic,
                              style:
                                  theme.textTheme.labelLarge?.copyWith(
                                    fontWeight: FontWeight.w600,
                                    color: index == widget.selectedIndex
                                        ? scheme.onPrimaryContainer
                                        : scheme.onSurfaceVariant,
                                  ) ??
                                  const TextStyle(),
                              child: Text(
                                widget.labels[index],
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
