import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

/// Material 3 Expressive 多浏览轮播（multi-browse carousel）。
///
/// 从 AndroidX Compose Material3 `HorizontalMultiBrowseCarousel` 的
/// keyline 布局算法移植：一屏内保持一个「大」焦点项和至多两个「小」项，
/// 滚动时相邻两项在大小尺寸之间连续插值，松手后吸附到最近的焦点位置，
/// 快速甩动则只前进一步（对应 `singleAdvanceFlingBehavior`）。
///
/// 非焦点项优先取焦点之后的条目，不足时回填焦点之前的条目，并据此
/// 决定对齐方式：队首为「大 + 小 + 小」（211），队尾为「小 + 小 + 大」
/// （112），队尾区域会向右留出与页面一致的边距。
///
/// 尺寸规则与原生一致：小项宽度优先取剩余空间均分值，并限制在
/// [minSmallItemWidth]..[maxSmallItemWidth]；大项随后吃掉全部剩余空间。
class MultiBrowseCarousel extends StatefulWidget {
  const MultiBrowseCarousel({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
    this.initialIndex = 0,
    this.height = 168,
    this.preferredItemWidth = 280,
    this.itemSpacing = 8,
    this.minSmallItemWidth = 40,
    this.maxSmallItemWidth = 56,
    this.horizontalPadding = 20,
  });

  /// 条目数量，通常由远程配置决定。
  final int itemCount;

  /// 构建单个条目；条目宽度会随滚动在「大 / 小」之间变化。
  final Widget Function(BuildContext context, int index) itemBuilder;

  /// 初始焦点下标。
  final int initialIndex;

  /// 轮播区域高度。
  final double height;

  /// 大项期望宽度，会被可用空间与大小项比例修正。
  final double preferredItemWidth;

  /// 条目间距。
  final double itemSpacing;

  /// 小项最小宽度。
  final double minSmallItemWidth;

  /// 小项最大宽度。
  final double maxSmallItemWidth;

  /// 焦点项一侧的页面留白：队首 / 中段作用在左侧，队尾作用在右侧。
  final double horizontalPadding;

  @override
  State<MultiBrowseCarousel> createState() => _MultiBrowseCarouselState();
}

class _MultiBrowseCarouselState extends State<MultiBrowseCarousel>
    with SingleTickerProviderStateMixin {
  /// 吸附动画使用的弹簧，接近原生 carousel 的阻尼手感。
  static const _spring = SpringDescription(
    mass: 1,
    stiffness: 380,
    damping: 32,
  );

  /// 触发「前进一步」的甩动速度，单位 px/s。
  static const _flingThreshold = 180.0;

  /// 拖拽超出两端时允许的最大位移，单位 px。
  static const _overscroll = 20.0;

  late final AnimationController _motion;

  /// 当前滚动位置，单位为「条目」：0 表示第一项为焦点，1.0 表示第二项。
  late double _position;

  double _step = 1;
  double _largeWidth = 1;
  double _smallWidth = 0;
  double _viewportWidth = 0;

  /// 焦点项之外最多同时可见的小项数量。
  static const _maxNonFocalCount = 2;

  int get _maxIndex => math.max(0, widget.itemCount - 1);

  @override
  void initState() {
    super.initState();
    _position = widget.initialIndex.clamp(0, _maxIndex).toDouble();
    _motion = AnimationController.unbounded(vsync: this, value: _position)
      ..addListener(_handleMotion);
  }

  @override
  void didUpdateWidget(MultiBrowseCarousel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.itemCount != oldWidget.itemCount) {
      _position = _position.clamp(0, _maxIndex).toDouble();
      _motion.value = _position;
    }
  }

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  void _handleMotion() {
    final value = _motion.value;
    if (value == _position) {
      return;
    }
    setState(() => _position = value);
  }

  /// 根据视口宽度计算大小项尺寸，规则对齐原生 `multiBrowseKeylineList`。
  void _updateGeometry(double viewportWidth) {
    final spacing = widget.itemSpacing;
    final available = math.max(1.0, viewportWidth - widget.horizontalPadding);
    final maxLarge = math.max(
      1.0,
      available - 2 * widget.minSmallItemWidth - 2 * spacing,
    );
    var large = widget.preferredItemWidth.clamp(1.0, maxLarge);
    var small = ((available - large - 2 * spacing) / 2).clamp(
      0.0,
      widget.maxSmallItemWidth,
    );
    // 小项被上限截断后，大项重新吃掉剩余空间。
    large = math.max(1.0, available - 2 * small - 2 * spacing);

    _viewportWidth = viewportWidth;
    _largeWidth = large;
    _smallWidth = small;
    _step = math.max(1.0, large + spacing);
  }

  /// 焦点落在 [snap] 时的完整布局。
  ///
  /// 非焦点项优先取焦点之后的条目，不足两个时用焦点之前的条目补齐；
  /// 出现前置小项时整体右对齐，从而在队尾形成 112 布局。
  /// 离屏条目也会给出虚拟位置，便于相邻吸附位置之间逐项插值。
  List<_CarouselSlot> _layoutAt(int snap) {
    final count = widget.itemCount;
    final maxIndex = _maxIndex;
    final spacing = widget.itemSpacing;
    final padding = widget.horizontalPadding;
    final large = _largeWidth;
    final small = _smallWidth;

    final afterCount = math.min(_maxNonFocalCount, maxIndex - snap);
    final beforeCount = math.min(_maxNonFocalCount - afterCount, snap);
    final firstVisible = snap - beforeCount;
    final lastVisible = snap + afterCount;

    final total =
        large +
        (beforeCount + afterCount) * small +
        (beforeCount + afterCount) * spacing;
    // 有前置小项时靠右，队首 / 中段靠左。
    final start = beforeCount > 0 ? _viewportWidth - padding - total : padding;

    final slots = <_CarouselSlot>[];
    // 可见区之前的离屏条目。
    for (var i = 0; i < firstVisible; i++) {
      final distance = firstVisible - i;
      slots.add(
        _CarouselSlot(left: start - distance * (small + spacing), width: small),
      );
    }

    // 可见条目：前置小项、焦点大项、后置小项。
    var x = start;
    for (var i = firstVisible; i <= lastVisible; i++) {
      final width = i == snap ? large : small;
      slots.add(_CarouselSlot(left: x, width: width));
      x += width + spacing;
    }

    // 可见区之后的离屏条目。
    for (var i = lastVisible + 1; i < count; i++) {
      slots.add(_CarouselSlot(left: x, width: small));
      x += small + spacing;
    }
    return slots;
  }

  /// 将当前位置插值成每个条目的左偏移与宽度。
  List<_CarouselSlot> _layoutSlots() {
    final maxIndex = _maxIndex;
    final position = _position.clamp(0.0, maxIndex.toDouble()).toDouble();
    final base = position.floor().clamp(0, maxIndex);
    final next = math.min(base + 1, maxIndex);
    final t = next == base ? 0.0 : (position - base).clamp(0.0, 1.0);

    final baseSlots = _layoutAt(base);
    final nextSlots = next == base ? baseSlots : _layoutAt(next);

    return [
      for (var i = 0; i < widget.itemCount; i++)
        _CarouselSlot(
          left: _lerp(baseSlots[i].left, nextSlots[i].left, t),
          width: _lerp(baseSlots[i].width, nextSlots[i].width, t),
        ),
    ];
  }

  static double _lerp(double a, double b, double t) => a + (b - a) * t;

  void _handleDragStart(DragStartDetails details) {
    _motion.stop();
  }

  void _handleDragUpdate(DragUpdateDetails details) {
    if (_step <= 0) {
      return;
    }
    final limit = _overscroll / _step;
    final next = (_position - details.delta.dx / _step).clamp(
      -limit,
      _maxIndex + limit,
    );
    // 通过控制器写入，监听器统一更新 _position。
    _motion.value = next;
  }

  void _handleDragEnd(DragEndDetails details) {
    final maxIndex = _maxIndex;
    if (maxIndex == 0) {
      return;
    }
    final velocity = details.velocity.pixelsPerSecond.dx;
    final position = _position.clamp(0.0, maxIndex.toDouble()).toDouble();

    final int target;
    if (velocity.abs() >= _flingThreshold) {
      // 快速甩动只前进一步，避免一次滑过太多条目。
      target = velocity < 0 ? position.floor() + 1 : position.ceil() - 1;
    } else {
      target = position.round();
    }
    _animateTo(target.clamp(0, maxIndex), -velocity / _step);
  }

  void _focusItem(int index) {
    _motion.stop();
    _animateTo(index.clamp(0, _maxIndex), 0);
  }

  void _animateTo(int index, double velocity) {
    _motion.animateWith(
      SpringSimulation(_spring, _position, index.toDouble(), velocity),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.itemCount <= 0) {
      return const SizedBox.shrink();
    }

    return SizedBox(
      height: widget.height,
      child: LayoutBuilder(
        builder: (context, constraints) {
          _updateGeometry(constraints.maxWidth);
          final slots = _layoutSlots();

          return ClipRect(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onHorizontalDragStart: _handleDragStart,
              onHorizontalDragUpdate: _handleDragUpdate,
              onHorizontalDragEnd: _handleDragEnd,
              child: Stack(
                children: [
                  for (var i = 0; i < slots.length; i++)
                    Positioned(
                      left: slots[i].left,
                      top: 0,
                      width: slots[i].width,
                      height: widget.height,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => _focusItem(i),
                        child: widget.itemBuilder(context, i),
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _CarouselSlot {
  const _CarouselSlot({required this.left, required this.width});

  final double left;
  final double width;
}
