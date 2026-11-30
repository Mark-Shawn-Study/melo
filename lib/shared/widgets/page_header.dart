import 'package:flutter/material.dart';

/// 一级导航页面的公共标题栏：左对齐、加粗。
///
/// 子页面可以传入 [leading]（例如返回按钮）和 [action]（例如右侧操作）。
class PageHeader extends StatelessWidget {
  const PageHeader({
    super.key,
    required this.title,
    this.leading,
    this.action,
    this.horizontalPadding = 14,
  });

  final String title;
  final Widget? leading;
  final Widget? action;

  /// 标题左右留白，默认与页面内容对齐；音乐库相关页面沿用 20。
  final double horizontalPadding;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Padding(
      padding: EdgeInsets.fromLTRB(
        horizontalPadding,
        16,
        horizontalPadding,
        12,
      ),
      child: SizedBox(
        height: 40,
        child: Row(
          children: [
            ?leading,
            if (leading != null) const SizedBox(width: 8),
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.6,
                ),
              ),
            ),
            ?action,
          ],
        ),
      ),
    );
  }
}
