import 'package:flutter/material.dart';

/// 标题栏圆形小按钮：白色本体 + 主题色图标。
class CircleIconButton extends StatelessWidget {
  const CircleIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.size = 40,
    this.iconSize = 20,
    this.foregroundColor,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;
  final double size;
  final double iconSize;

  /// 默认使用主题主色；删除等场景可以传入主题错误色。
  final Color? foregroundColor;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return IconButton(
      onPressed: onPressed,
      tooltip: tooltip,
      icon: Icon(icon, size: iconSize),
      style: IconButton.styleFrom(
        backgroundColor: Colors.white,
        foregroundColor: foregroundColor ?? scheme.primary,
        shape: const CircleBorder(),
        padding: EdgeInsets.zero,
        minimumSize: Size(size, size),
        fixedSize: Size(size, size),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
    );
  }
}
