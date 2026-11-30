import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/theme_presets.dart';
import '../../../shared/haptics/app_haptics.dart';
import '../settings_controller.dart';
import 'settings_tile.dart';

/// 主题色卡片：固定主题色板与「跟随封面取色」开关。
///
/// 交互逻辑与 PixelPlayer 一致：
/// - 色板可横向滑动，右侧渐变提示还有更多颜色；
/// - 选中的色块带对勾与外发光，最右侧的「A」表示跟随封面取色。
class ThemeColorSettingsCard extends ConsumerWidget {
  const ThemeColorSettingsCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsControllerProvider);
    final controller = ref.read(settingsControllerProvider.notifier);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Material(
      color: scheme.surfaceContainer,
      borderRadius: SettingsGroupShape.of(context),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.palette_outlined, size: 24, color: scheme.secondary),
                const SizedBox(width: 16),
                Expanded(
                  child: Text(
                    '改变 APP 为用户呈现的视觉氛围',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: _ThemeSwatches(
                    selectedColor: settings.coverThemeEnabled
                        ? null
                        : settings.themeSeedColor,
                    onSelected: (color) {
                      AppHaptics.selectionClick();
                      controller.setThemeSeedColor(color.toARGB32());
                    },
                  ),
                ),
                const SizedBox(width: 8),
                _AutoCircle(
                  key: const ValueKey('theme-auto-cover'),
                  tooltip: '跟随封面取色',
                  selected: settings.coverThemeEnabled,
                  onTap: () {
                    AppHaptics.selectionClick();
                    controller.setCoverThemeEnabled(true);
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// 深色模式卡片：明暗开关与「跟随系统」圆钮。
///
/// 跟随系统时开关锁定，并展示系统当前的明暗状态；右侧「A」用于切换。
class DarkModeSettingsCard extends ConsumerWidget {
  const DarkModeSettingsCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(
      settingsControllerProvider.select((settings) => settings.themeMode),
    );
    final controller = ref.read(settingsControllerProvider.notifier);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final followsSystem = themeMode == ThemeMode.system;
    final systemDark =
        MediaQuery.platformBrightnessOf(context) == Brightness.dark;
    final isDark = followsSystem ? systemDark : themeMode == ThemeMode.dark;

    return Material(
      color: scheme.surfaceContainer,
      borderRadius: SettingsGroupShape.of(context),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Icon(Icons.dark_mode_outlined, size: 24, color: scheme.secondary),
            const SizedBox(width: 16),
            Expanded(
              child: Text(
                '用于帮助用户适应不同环境光下的视觉体验',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Switch(
              value: isDark,
              onChanged: followsSystem
                  ? null
                  : (value) {
                      AppHaptics.selectionClick();
                      controller.setThemeMode(
                        value ? ThemeMode.dark : ThemeMode.light,
                      );
                    },
            ),
            const SizedBox(width: 8),
            _AutoCircle(
              key: const ValueKey('theme-auto-mode'),
              tooltip: '跟随系统',
              selected: followsSystem,
              onTap: () {
                AppHaptics.selectionClick();
                controller.setThemeMode(
                  followsSystem
                      ? (systemDark ? ThemeMode.dark : ThemeMode.light)
                      : ThemeMode.system,
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// 可横向滑动的固定主题色板，右侧渐变提示还有更多颜色。
class _ThemeSwatches extends StatelessWidget {
  const _ThemeSwatches({required this.selectedColor, required this.onSelected});

  /// 当前选中的固定主题色；跟随封面取色时为 null。
  final int? selectedColor;

  final ValueChanged<Color> onSelected;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Stack(
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final preset in themePresets)
                Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: _SwatchCircle(
                    key: ValueKey('theme-swatch-${preset.color.toARGB32()}'),
                    preset: preset,
                    selected: selectedColor == preset.color.toARGB32(),
                    onTap: () => onSelected(preset.color),
                  ),
                ),
            ],
          ),
        ),
        Positioned(
          right: 0,
          top: 0,
          bottom: 0,
          child: IgnorePointer(
            child: Container(
              width: 28,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.centerLeft,
                  end: Alignment.centerRight,
                  colors: [
                    scheme.surfaceContainer.withValues(alpha: 0),
                    scheme.surfaceContainer,
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _SwatchCircle extends StatelessWidget {
  const _SwatchCircle({
    super.key,
    required this.preset,
    required this.selected,
    required this.onTap,
  });

  final ThemePreset preset;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Semantics(
      button: true,
      selected: selected,
      label: '${preset.label}主题',
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: preset.color,
            shape: BoxShape.circle,
            boxShadow: selected
                ? [
                    BoxShadow(
                      color: preset.color.withValues(alpha: 0.4),
                      blurRadius: 8,
                      spreadRadius: 1,
                    ),
                  ]
                : null,
            border: Border.all(
              color: selected ? scheme.onSurface : Colors.transparent,
              width: 2.5,
            ),
          ),
          child: selected
              ? const Icon(Icons.check_rounded, size: 18, color: Colors.white)
              : null,
        ),
      ),
    );
  }
}

/// 圆形「A」按钮，与 PixelPlayer 的自动选项一致。
class _AutoCircle extends StatelessWidget {
  const _AutoCircle({
    super.key,
    required this.tooltip,
    required this.selected,
    required this.onTap,
  });

  final String tooltip;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        selected: selected,
        label: tooltip,
        child: GestureDetector(
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: selected ? scheme.primary : scheme.surfaceContainerHighest,
              border: Border.all(
                color: selected ? scheme.primary : scheme.outlineVariant,
                width: 2,
              ),
            ),
            alignment: Alignment.center,
            child: Text(
              'A',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: selected ? scheme.onPrimary : scheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
