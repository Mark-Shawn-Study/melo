import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../lyrics_controller.dart';
import '../sleep_timer_controller.dart';

/// 歌词设置抽屉。
///
/// 布局对齐 PixelPlayer 的 `LyricsMoreBottomSheet`：不设整页标题，
/// 用主题色分区标签 + 分组圆角卡片组织内容，开关行整行可点击；
/// 歌词页在抽屉打开期间会实时应用改动。
///
/// 同步控件本体显示在歌词页底部，抽屉里只保留「调整同步」入口。
Future<void> showLyricsSettingsSheet(
  BuildContext context, {
  required bool showSyncAction,
  required VoidCallback onShowSyncControls,
}) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheetContext) => _LyricsSettingsSheet(
      showSyncAction: showSyncAction,
      onShowSyncControls: onShowSyncControls,
    ),
  );
}

class _LyricsSettingsSheet extends ConsumerWidget {
  const _LyricsSettingsSheet({
    required this.showSyncAction,
    required this.onShowSyncControls,
  });

  /// 逐行歌词可用时，展示「调整同步」入口。
  final bool showSyncAction;
  final VoidCallback onShowSyncControls;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(lyricsDisplaySettingsProvider);
    final controller = ref.read(lyricsDisplaySettingsProvider.notifier);
    final lyrics = ref.watch(currentLyricsProvider).asData?.value;
    final sleepTimer = ref.watch(sleepTimerControllerProvider);
    final sleepTimerController = ref.read(
      sleepTimerControllerProvider.notifier,
    );

    final translationAvailable = lyrics?.hasTranslations ?? false;
    final romanizationAvailable = lyrics?.hasRomanization ?? false;

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (showSyncAction) ...[
              const _SectionLabel('歌词'),
              _SheetGroup(
                children: [
                  _ActionTile(
                    icon: Icons.tune_rounded,
                    title: '调整同步',
                    onTap: () {
                      Navigator.of(context).pop();
                      onShowSyncControls();
                    },
                  ),
                ],
              ),
              const SizedBox(height: 10),
            ],
            const _SectionLabel('显示'),
            _SheetGroup(
              children: [
                _SwitchTile(
                  icon: Icons.translate_rounded,
                  title: '翻译',
                  availableHint: '当前歌词暂无翻译',
                  available: translationAvailable,
                  value: settings.showTranslation,
                  onChanged: controller.setShowTranslation,
                ),
                _SwitchTile(
                  icon: Icons.record_voice_over_rounded,
                  title: '罗马音',
                  availableHint: '当前歌词暂无罗马音',
                  available: romanizationAvailable,
                  value: settings.showRomanization,
                  onChanged: controller.setShowRomanization,
                ),
              ],
            ),
            const SizedBox(height: 10),
            const _SectionLabel('睡眠定时器'),
            _SheetGroup(
              children: [
                _SleepTimerPanel(
                  state: sleepTimer,
                  onStart: sleepTimerController.start,
                  onCancel: sleepTimerController.cancel,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// 动作行：点击后执行操作，不保留开关状态。
class _ActionTile extends StatelessWidget {
  const _ActionTile({
    required this.icon,
    required this.title,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Row(
          children: [
            Icon(icon, size: 22, color: scheme.onSurface),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                title,
                style: theme.textTheme.bodyLarge?.copyWith(
                  color: scheme.onSurface,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 睡眠定时器面板：预设时长滑杆 + 自定义时长 + 取消。
///
/// 参照 PixelPlayer 的 `TimerOptionsBottomSheet`：预设时长滑杆放在
/// 圆角卡片中；两侧按钮分别使用左圆右方、左方右圆的胶囊造型。
class _SleepTimerPanel extends StatefulWidget {
  const _SleepTimerPanel({
    required this.state,
    required this.onStart,
    required this.onCancel,
  });

  final SleepTimerState state;
  final ValueChanged<Duration> onStart;
  final VoidCallback onCancel;

  @override
  State<_SleepTimerPanel> createState() => _SleepTimerPanelState();
}

class _SleepTimerPanelState extends State<_SleepTimerPanel> {
  /// 与 PixelPlayer 的 `predefinedTimes` 保持一致，0 表示关闭。
  static const _presetMinutes = [0, 5, 10, 15, 20, 30, 45, 60];

  late int _sliderIndex;

  /// 正在拖动滑杆：期间状态文案跟随滑杆位置，而不是已生效的定时。
  var _dragging = false;

  @override
  void initState() {
    super.initState();
    _sliderIndex = _indexForState(widget.state);
  }

  @override
  void didUpdateWidget(covariant _SleepTimerPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 每秒的倒计时刷新不需要打断拖动；只在开关状态或时长变化时同步。
    if (oldWidget.state.isActive != widget.state.isActive ||
        oldWidget.state.duration != widget.state.duration) {
      final index = _indexForState(widget.state);
      if (index != _sliderIndex) {
        setState(() => _sliderIndex = index);
      }
    }
  }

  /// 当前定时时长对应的预设挡位；自定义时长回落到「关闭」。
  int _indexForState(SleepTimerState state) {
    if (!state.isActive) {
      return 0;
    }
    final index = _presetMinutes.indexOf(state.duration.inMinutes);
    return index < 0 ? 0 : index;
  }

  static String _labelFor(int minutes) {
    return minutes == 0 ? '关闭' : '$minutes 分钟';
  }

  /// 面板唯一的标题/状态文案：未开启时显示「关闭」，开启后显示当前模式。
  String get _selectionText {
    if (_dragging) {
      return _labelFor(_presetMinutes[_sliderIndex]);
    }
    final state = widget.state;
    if (!state.isActive) {
      return '关闭';
    }
    final minutes = state.duration.inMinutes;
    return _presetMinutes.contains(minutes) ? '$minutes 分钟' : '自定义';
  }

  static String _remainingText(Duration remaining) {
    final total = remaining.inSeconds < 0 ? 0 : remaining.inSeconds;
    final hours = total ~/ 3600;
    final minutes = (total % 3600) ~/ 60;
    final seconds = total % 60;
    final mm = minutes.toString().padLeft(2, '0');
    final ss = seconds.toString().padLeft(2, '0');
    return hours > 0 ? '$hours:$mm:$ss' : '$minutes:$ss';
  }

  Future<void> _pickCustomDuration() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: const TimeOfDay(hour: 0, minute: 15),
      helpText: '设置自定义时长',
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (picked == null) {
      return;
    }
    final minutes = picked.hour * 60 + picked.minute;
    if (minutes > 0) {
      widget.onStart(Duration(minutes: minutes));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final state = widget.state;

    /// 倒计时期间锁定滑杆和自定义入口，避免误操作覆盖当前定时；
    /// 只有取消或到点后才能重新设定。
    final locked = state.isActive;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.bedtime_rounded,
                size: 18,
                color: scheme.onSurfaceVariant,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(text: _selectionText),
                      if (state.isActive)
                        TextSpan(
                          text: ' · ${_remainingText(state.remaining)} 后关闭',
                          style: TextStyle(
                            color: scheme.primary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                    ],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(18),
            ),
            child: SliderTheme(
              data: SliderTheme.of(context).copyWith(year2023: false),
              child: Slider(
                value: _sliderIndex.toDouble(),
                min: 0,
                max: (_presetMinutes.length - 1).toDouble(),
                divisions: _presetMinutes.length - 1,
                label: _labelFor(_presetMinutes[_sliderIndex]),
                onChangeStart: locked
                    ? null
                    : (_) => setState(() => _dragging = true),
                onChanged: locked
                    ? null
                    : (value) {
                        setState(() => _sliderIndex = value.round());
                      },
                onChangeEnd: locked
                    ? null
                    : (value) {
                        final index = value.round().clamp(
                          0,
                          _presetMinutes.length - 1,
                        );
                        setState(() => _dragging = false);
                        final minutes = _presetMinutes[index];
                        if (minutes == 0) {
                          widget.onCancel();
                        } else {
                          widget.onStart(Duration(minutes: minutes));
                        }
                      },
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: FilledButton(
                  onPressed: locked ? null : _pickCustomDuration,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                    padding: EdgeInsets.zero,
                    shape: const RoundedRectangleBorder(
                      borderRadius: BorderRadius.horizontal(
                        left: Radius.circular(50),
                        right: Radius.circular(8),
                      ),
                    ),
                  ),
                  child: const Text('自定义时间'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton(
                  onPressed: state.isActive ? widget.onCancel : null,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                    padding: EdgeInsets.zero,
                    backgroundColor: scheme.errorContainer,
                    foregroundColor: scheme.onErrorContainer,
                    disabledBackgroundColor: scheme.surfaceContainerHighest,
                    disabledForegroundColor: scheme.onSurfaceVariant.withValues(
                      alpha: 0.38,
                    ),
                    shape: const RoundedRectangleBorder(
                      borderRadius: BorderRadius.horizontal(
                        left: Radius.circular(8),
                        right: Radius.circular(50),
                      ),
                    ),
                  ),
                  child: const Text('取消定时器'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 分区标签：与 PixelPlayer 一致，使用主题色强调分组。
class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 0, 6, 6),
      child: Text(
        label,
        style: theme.textTheme.titleSmall?.copyWith(
          color: theme.colorScheme.primary,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

/// 分组容器：2dp 间隔的独立圆角卡片，首尾外圈更大。
class _SheetGroup extends StatelessWidget {
  const _SheetGroup({required this.children});

  final List<Widget> children;

  BorderRadius _radiusFor(int index) {
    if (children.length == 1) {
      return BorderRadius.circular(24);
    }
    final isFirst = index == 0;
    final isLast = index == children.length - 1;
    return BorderRadius.only(
      topLeft: Radius.circular(isFirst ? 18 : 8),
      topRight: Radius.circular(isFirst ? 18 : 8),
      bottomLeft: Radius.circular(isLast ? 24 : 8),
      bottomRight: Radius.circular(isLast ? 24 : 8),
    );
  }

  @override
  Widget build(BuildContext context) {
    final background = Theme.of(context).colorScheme.onSurface
        .withValues(alpha: 0.08);

    return Column(
      children: [
        for (var index = 0; index < children.length; index++) ...[
          if (index > 0) const SizedBox(height: 2),
          Material(
            color: background,
            borderRadius: _radiusFor(index),
            clipBehavior: Clip.antiAlias,
            child: children[index],
          ),
        ],
      ],
    );
  }
}

/// 开关行：整行可点击，当前歌词不支持时置灰并给出提示。
class _SwitchTile extends StatelessWidget {
  const _SwitchTile({
    required this.icon,
    required this.title,
    required this.availableHint,
    required this.available,
    required this.value,
    required this.onChanged,
  });

  final IconData icon;
  final String title;

  /// 当前歌词不支持该内容时展示的提示。
  final String availableHint;
  final bool available;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final foreground = available
        ? scheme.onSurface
        : scheme.onSurface.withValues(alpha: 0.38);
    final secondary = available
        ? scheme.onSurfaceVariant
        : scheme.onSurface.withValues(alpha: 0.38);

    return InkWell(
      onTap: available ? () => onChanged(!value) : null,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
        child: Row(
          children: [
            Icon(icon, size: 22, color: foreground),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      color: foreground,
                    ),
                  ),
                  if (!available) ...[
                    const SizedBox(height: 2),
                    Text(
                      availableHint,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: secondary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Switch(
              value: available && value,
              onChanged: available ? onChanged : null,
            ),
          ],
        ),
      ),
    );
  }
}
