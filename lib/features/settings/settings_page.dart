import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../shared/layout/bottom_chrome.dart';
import '../../shared/widgets/page_header.dart';
import 'settings_category.dart';

/// 设置一级页：分类卡片列表，点击进入对应的二级设置页。
class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final categories = SettingsCategory.values;
    final theme = Theme.of(context);
    final brightness = theme.brightness;
    final bottomPadding =
        BottomChrome.contentInset + MediaQuery.paddingOf(context).bottom + 32;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            const PageHeader(title: '设置'),
            Expanded(
              child: ListView(
                padding: EdgeInsets.fromLTRB(14, 4, 14, bottomPadding),
                children: [
                  // 「账号」独立成卡：四角固定 24，不参与下方分类组的相邻圆角计算。
                  _SettingsEntryTile(
                    title: '账号',
                    subtitle: 'Melo 账号与个人资料',
                    icon: Icons.person_outline_rounded,
                    background: brightness == Brightness.dark
                        ? const Color(0xFF2F4A32)
                        : const Color(0xFFD7F0DC),
                    foreground: brightness == Brightness.dark
                        ? const Color(0xFFC6EFC9)
                        : const Color(0xFF1E4620),
                    shape: BorderRadius.circular(24),
                    onTap: () => context.push<void>('/settings/account'),
                  ),
                  const SizedBox(height: 2),
                  for (var index = 0; index < categories.length; index++) ...[
                    if (index > 0) const SizedBox(height: 2),
                    _SettingsEntryTile(
                      title: categories[index].title,
                      subtitle: categories[index].subtitle,
                      icon: categories[index].icon,
                      background: categories[index].backgroundFor(brightness),
                      foreground: categories[index].foregroundFor(brightness),
                      shape: _categoryShape(index, categories.length),
                      onTap: () => context.push(categories[index].path),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 首尾卡片保留 24 圆角、中间收窄到 4，配合 2dp 缝隙形成整组卡片的观感。
BorderRadius _categoryShape(int index, int total) {
  if (total == 1) {
    return BorderRadius.circular(24);
  }
  if (index == 0) {
    return const BorderRadius.only(
      topLeft: Radius.circular(24),
      topRight: Radius.circular(24),
      bottomLeft: Radius.circular(4),
      bottomRight: Radius.circular(4),
    );
  }
  if (index == total - 1) {
    return const BorderRadius.only(
      topLeft: Radius.circular(4),
      topRight: Radius.circular(4),
      bottomLeft: Radius.circular(24),
      bottomRight: Radius.circular(24),
    );
  }
  return BorderRadius.circular(4);
}

class _SettingsEntryTile extends StatelessWidget {
  const _SettingsEntryTile({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.background,
    required this.foreground,
    required this.shape,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final Color background;
  final Color foreground;
  final BorderRadius shape;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Material(
      color: scheme.surfaceContainer,
      borderRadius: shape,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: 88,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    color: background,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(icon, size: 24, color: foreground),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        subtitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: scheme.onSurface.withValues(alpha: 0.65),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
