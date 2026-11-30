import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

/// 发现页顶部搜索框。只作为跳转入口，输入能力被禁用。
class DiscoverSearchEntry extends StatelessWidget {
  const DiscoverSearchEntry({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(999),
      borderSide: BorderSide.none,
    );

    return Semantics(
      button: true,
      label: '搜索歌曲、歌手、专辑',
      child: TextField(
        readOnly: true,
        canRequestFocus: false,
        showCursor: false,
        onTap: () => context.push('/search'),
        style: theme.textTheme.bodyMedium,
        decoration: InputDecoration(
          hintText: '搜索歌曲、歌手、专辑',
          hintStyle: theme.textTheme.bodyMedium?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
          prefixIcon: Icon(
            Icons.search_rounded,
            size: 20,
            color: scheme.onSurfaceVariant,
          ),
          filled: true,
          fillColor: scheme.surfaceContainerHigh,
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(vertical: 14),
          border: border,
          enabledBorder: border,
          focusedBorder: border,
        ),
      ),
    );
  }
}
