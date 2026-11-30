import 'package:flutter/material.dart';

/// 分组内条目的圆角：首尾 24、中间 4，与 PixelPlayer 的相邻列表一致。
///
/// 由 [SettingsSection] 按条目位置注入，条目自身通过 [SettingsGroupShape.of]
/// 读取，从而让相邻卡片的圆角随位置变化。
class SettingsGroupShape extends InheritedWidget {
  const SettingsGroupShape({
    super.key,
    required this.borderRadius,
    required super.child,
  });

  final BorderRadius borderRadius;

  static BorderRadius of(BuildContext context) {
    final shape = context
        .dependOnInheritedWidgetOfExactType<SettingsGroupShape>();
    return shape?.borderRadius ?? BorderRadius.circular(10);
  }

  @override
  bool updateShouldNotify(SettingsGroupShape oldWidget) {
    return borderRadius != oldWidget.borderRadius;
  }
}

/// 组内条目的圆角：只有一项时四角 24；首项上 24 / 下 4；末项上 4 / 下 24。
BorderRadius settingsGroupShapeAt(int index, int total) {
  if (total <= 1) {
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

/// 设置分组：小号主色标题 + 一组相邻拼接的圆角卡片。
///
/// 首尾条目保留 24 圆角、中间收窄到 4，配合 2dp 缝隙形成整组卡片的观感。
class SettingsSection extends StatelessWidget {
  const SettingsSection({
    super.key,
    required this.title,
    required this.children,
  });

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final count = children.length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          child: Text(
            title,
            style: theme.textTheme.labelMedium?.copyWith(
              color: theme.colorScheme.primary,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        for (var index = 0; index < count; index++) ...[
          if (index > 0) const SizedBox(height: 2),
          SettingsGroupShape(
            borderRadius: settingsGroupShapeAt(index, count),
            child: children[index],
          ),
        ],
        const SizedBox(height: 10),
      ],
    );
  }
}

/// 普通设置条目：图标 + 标题 / 说明 + 当前值胶囊或尾部控件。
class SettingsTile extends StatelessWidget {
  const SettingsTile({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.badge,
    this.onTap,
    this.destructive = false,
    this.showChevron = false,
    this.trailing,
  });

  final IconData icon;
  final String title;
  final String? subtitle;

  /// 标题下方的当前值胶囊，例如「跟随系统」「12.3 MB」。
  final String? badge;

  final VoidCallback? onTap;

  /// 破坏性操作使用错误色图文。
  final bool destructive;

  /// 仅在点击后跳转到新页面时显示右箭头。
  final bool showChevron;

  /// 自定义尾部控件；优先级高于 [showChevron]。
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return _SettingsTileShell(
      icon: icon,
      title: title,
      subtitle: subtitle,
      badge: badge,
      trailing: trailing,
      onTap: onTap,
      destructive: destructive,
      showChevron: showChevron,
    );
  }
}

/// 开关设置条目；点击整行也能切换。
class SettingsSwitchTile extends StatelessWidget {
  const SettingsSwitchTile({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final enabled = onChanged != null;
    return _SettingsTileShell(
      icon: icon,
      title: title,
      subtitle: subtitle,
      onTap: enabled ? () => onChanged!(!value) : null,
      trailing: Switch(
        value: value,
        onChanged: onChanged,
        thumbIcon: WidgetStateProperty.resolveWith((states) {
          return Icon(
            states.contains(WidgetState.selected)
                ? Icons.check_rounded
                : Icons.close_rounded,
            size: 16,
          );
        }),
      ),
    );
  }
}

/// 选择类设置条目：点击后在底部抽屉中选择一项。
///
/// [onChanged] 为 null 时条目不可点击，用于依赖前置条件暂时无法修改的设置。
class SettingsChoiceTile<T> extends StatelessWidget {
  const SettingsChoiceTile({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    required this.value,
    required this.options,
    required this.labelOf,
    required this.onChanged,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final T value;
  final List<T> options;
  final String Function(T) labelOf;
  final ValueChanged<T>? onChanged;

  Future<void> _pick(BuildContext context) async {
    final callback = onChanged;
    if (callback == null) {
      return;
    }
    final selected = await showSettingsChoiceSheet<T>(
      context: context,
      title: title,
      options: options,
      selected: value,
      labelOf: labelOf,
    );
    if (selected != null && selected != value) {
      callback(selected);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SettingsTile(
      icon: icon,
      title: title,
      subtitle: subtitle,
      badge: labelOf(value),
      onTap: onChanged == null ? null : () => _pick(context),
    );
  }
}

/// 底部选项抽屉：标题 + 一组高 60 的圆角选项，选中项用主色容器高亮。
Future<T?> showSettingsChoiceSheet<T>({
  required BuildContext context,
  required String title,
  required List<T> options,
  required T selected,
  required String Function(T) labelOf,
}) {
  return showModalBottomSheet<T>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheetContext) {
      final theme = Theme.of(sheetContext);

      return SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 16),
              for (var index = 0; index < options.length; index++) ...[
                if (index > 0) const SizedBox(height: 8),
                _ChoiceOption(
                  label: labelOf(options[index]),
                  selected: options[index] == selected,
                  onTap: () => Navigator.of(sheetContext).pop(options[index]),
                ),
              ],
            ],
          ),
        ),
      );
    },
  );
}

class _ChoiceOption extends StatelessWidget {
  const _ChoiceOption({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final foreground = selected ? scheme.onPrimaryContainer : scheme.onSurface;

    return Material(
      color: selected ? scheme.primaryContainer : scheme.surfaceContainer,
      borderRadius: BorderRadius.circular(24),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: 72,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    label,
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: foreground,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
                    ),
                  ),
                ),
                if (selected)
                  Icon(Icons.check_rounded, size: 24, color: foreground),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SettingsTileShell extends StatelessWidget {
  const _SettingsTileShell({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.badge,
    required this.trailing,
    required this.onTap,
    this.destructive = false,
    this.showChevron = false,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final String? badge;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool destructive;
  final bool showChevron;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final titleColor = destructive ? scheme.error : scheme.onSurface;
    final iconColor = destructive ? scheme.error : scheme.secondary;

    return Material(
      color: scheme.surfaceContainer,
      borderRadius: SettingsGroupShape.of(context),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Icon(icon, size: 24, color: iconColor),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: titleColor,
                      ),
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 6),
                      Text(
                        subtitle!,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                    if (badge != null) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: scheme.surfaceContainerLowest,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          badge!,
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: scheme.primary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (trailing != null) ...[
                const SizedBox(width: 8),
                trailing!,
              ] else if (showChevron) ...[
                const SizedBox(width: 8),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 24,
                  color: scheme.onSurfaceVariant,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
