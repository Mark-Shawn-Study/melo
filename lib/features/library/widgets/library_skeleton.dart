import 'package:flutter/material.dart';

/// 读取收藏 / 歌单时的呼吸骨架，参数对齐 SPICaMusic：
/// alpha 0.45 → 1.0、800ms、反向循环，骨块色 surfaceContainerHigh。
class LibrarySkeletonRows extends StatefulWidget {
  const LibrarySkeletonRows({super.key, this.rowCount = 6});

  final int rowCount;

  @override
  State<LibrarySkeletonRows> createState() => _LibrarySkeletonRowsState();
}

class _LibrarySkeletonRowsState extends State<LibrarySkeletonRows>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 800),
  );
  late final Animation<double> _breath = Tween<double>(
    begin: 0.45,
    end: 1,
  ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOut));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.stop();
      _controller.value = 1;
    } else if (!_controller.isAnimating) {
      _controller.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bone = Theme.of(context).colorScheme.surfaceContainerHigh;

    return AnimatedBuilder(
      animation: _breath,
      builder: (context, child) =>
          Opacity(opacity: _breath.value, child: child),
      child: Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Column(
          children: [
            for (var index = 0; index < widget.rowCount; index++)
              _SkeletonRow(color: bone),
          ],
        ),
      ),
    );
  }
}

/// 在线歌单网格的呼吸骨架，版式与真实歌单卡一致。
class LibrarySkeletonGrid extends StatefulWidget {
  const LibrarySkeletonGrid({super.key, this.itemCount = 6});

  final int itemCount;

  @override
  State<LibrarySkeletonGrid> createState() => _LibrarySkeletonGridState();
}

class _LibrarySkeletonGridState extends State<LibrarySkeletonGrid>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 800),
  );
  late final Animation<double> _breath = Tween<double>(
    begin: 0.45,
    end: 1,
  ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOut));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.stop();
      _controller.value = 1;
    } else if (!_controller.isAnimating) {
      _controller.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bone = Theme.of(context).colorScheme.surfaceContainerHigh;

    return AnimatedBuilder(
      animation: _breath,
      builder: (context, child) =>
          Opacity(opacity: _breath.value, child: child),
      child: GridView.builder(
        padding: const EdgeInsets.only(top: 4),
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          mainAxisSpacing: 12,
          crossAxisSpacing: 16,
          childAspectRatio: 0.78,
        ),
        itemCount: widget.itemCount,
        itemBuilder: (context, index) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: bone,
                  borderRadius: BorderRadius.circular(18),
                ),
              ),
            ),
            const SizedBox(height: 8),
            FractionallySizedBox(
              widthFactor: 0.65,
              child: _Bone(height: 14, radius: 8, color: bone),
            ),
            const SizedBox(height: 6),
            FractionallySizedBox(
              widthFactor: 0.35,
              child: _Bone(height: 10, radius: 8, color: bone),
            ),
          ],
        ),
      ),
    );
  }
}

class _SkeletonRow extends StatelessWidget {
  const _SkeletonRow({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
      child: Row(
        children: [
          _Bone(width: 48, height: 48, radius: 12, color: color),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FractionallySizedBox(
                  widthFactor: 0.55,
                  child: _Bone(height: 14, radius: 8, color: color),
                ),
                const SizedBox(height: 8),
                FractionallySizedBox(
                  widthFactor: 0.32,
                  child: _Bone(height: 10, radius: 8, color: color),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          _Bone(width: 36, height: 10, radius: 8, color: color),
        ],
      ),
    );
  }
}

class _Bone extends StatelessWidget {
  const _Bone({
    this.width,
    required this.height,
    required this.radius,
    required this.color,
  });

  final double? width;
  final double height;
  final double radius;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(radius),
      ),
    );
  }
}
