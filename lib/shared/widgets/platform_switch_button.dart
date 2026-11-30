import 'package:flutter/material.dart';

/// 圆形平台切换按钮：点击在平台之间轮转。
///
/// 传入 [iconAsset] 时展示平台官方图标，否则回退到 [label] 文本。
/// 搜索页与音乐库「在线」页共用；[size] 用于适配不同高度的标题栏 / 搜索行。
class PlatformSwitchButton extends StatelessWidget {
  const PlatformSwitchButton({
    super.key,
    required this.label,
    required this.onTap,
    this.iconAsset,
    this.size = 40,
  });

  /// 平台图标自带约 5% 的透明留白和圆角，略微放大后再由圆形按钮裁剪，
  /// 让图标的实色区域铺满整个按钮，而不是露出一圈底色。
  static const _iconOverscan = 1.16;

  final String label;
  final String? iconAsset;
  final VoidCallback onTap;
  final double size;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final asset = iconAsset;

    return Tooltip(
      message: '切换平台',
      child: SizedBox(
        width: size,
        height: size,
        child: Material(
          color: scheme.surfaceContainerHigh,
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            customBorder: const CircleBorder(),
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 160),
              transitionBuilder: (child, animation) =>
                  FadeTransition(opacity: animation, child: child),
              child: asset == null
                  ? Center(
                      child: Text(
                        label,
                        key: ValueKey(label),
                        style: theme.textTheme.labelMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: scheme.primary,
                        ),
                      ),
                    )
                  : Transform.scale(
                      key: ValueKey(asset),
                      scale: _iconOverscan,
                      child: Image.asset(
                        asset,
                        width: size,
                        height: size,
                        fit: BoxFit.cover,
                        filterQuality: FilterQuality.medium,
                        semanticLabel: label,
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}
