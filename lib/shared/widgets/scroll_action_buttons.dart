import 'package:flutter/material.dart';

/// 页面右下角的浮动滚动操作。
///
/// 向下滚动后淡入「回到顶部」；当前列表包含正在播放的歌曲时，
/// 在其下方再显示「定位到正在播放」，两者样式一致。
class ScrollActionButtons extends StatefulWidget {
  const ScrollActionButtons({
    super.key,
    required this.controller,
    this.onLocate,
    this.showAfter = 24,
  });

  /// 页面滚动控制器，同时用于判断按钮显隐与回到顶部。
  final ScrollController controller;

  /// 定位到正在播放歌曲的回调；为 null 时不显示定位按钮。
  final VoidCallback? onLocate;

  /// 向下滚动超过该距离后显示按钮。
  final double showAfter;

  @override
  State<ScrollActionButtons> createState() => _ScrollActionButtonsState();
}

class _ScrollActionButtonsState extends State<ScrollActionButtons> {
  static const _animationDuration = Duration(milliseconds: 180);

  bool _visible = false;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_handleScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) => _handleScroll());
  }

  @override
  void didUpdateWidget(covariant ScrollActionButtons oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_handleScroll);
      widget.controller.addListener(_handleScroll);
      WidgetsBinding.instance.addPostFrameCallback((_) => _handleScroll());
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_handleScroll);
    super.dispose();
  }

  void _handleScroll() {
    if (!mounted || !widget.controller.hasClients) {
      return;
    }
    final visible = widget.controller.offset > widget.showAfter;
    if (visible != _visible) {
      setState(() => _visible = visible);
    }
  }

  void _scrollToTop() {
    final controller = widget.controller;
    if (!controller.hasClients) {
      return;
    }
    controller.animateTo(
      0,
      duration: const Duration(milliseconds: 420),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      ignoring: !_visible,
      child: AnimatedOpacity(
        opacity: _visible ? 1 : 0,
        duration: _animationDuration,
        curve: Curves.easeOutCubic,
        child: AnimatedScale(
          scale: _visible ? 1 : 0.9,
          alignment: Alignment.bottomRight,
          duration: _animationDuration,
          curve: Curves.easeOutCubic,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _FloatingCircleButton(
                icon: Icons.arrow_upward_rounded,
                tooltip: '回到顶部',
                onTap: _scrollToTop,
              ),
              if (widget.onLocate != null) ...[
                const SizedBox(height: 10),
                _FloatingCircleButton(
                  icon: Icons.my_location_rounded,
                  tooltip: '定位到正在播放',
                  onTap: widget.onLocate!,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// 圆形的浮动图标按钮，沿用页面圆形按钮的语言并抬高一层阴影。
class _FloatingCircleButton extends StatelessWidget {
  const _FloatingCircleButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Tooltip(
      message: tooltip,
      child: Material(
        color: scheme.surfaceContainerHigh,
        elevation: 3,
        shadowColor: Colors.black.withValues(alpha: 0.24),
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: SizedBox(
            width: 44,
            height: 44,
            child: Center(child: Icon(icon, size: 22, color: scheme.primary)),
          ),
        ),
      ),
    );
  }
}
