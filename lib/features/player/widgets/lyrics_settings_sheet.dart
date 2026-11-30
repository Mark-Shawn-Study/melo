import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../lyrics_controller.dart';

/// 歌词设置抽屉：同步偏移调节，以及译文、罗马音开关。
///
/// 样式与播放页的其它抽屉一致：跟随全局主题的表面色、顶部拖拽条、
/// 标题使用 `titleLarge`；歌词页在抽屉打开期间会实时应用改动。
Future<void> showLyricsSettingsSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheetContext) => const _LyricsSettingsSheet(),
  );
}

class _LyricsSettingsSheet extends ConsumerWidget {
  const _LyricsSettingsSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final settings = ref.watch(lyricsDisplaySettingsProvider);
    final controller = ref.read(lyricsDisplaySettingsProvider.notifier);
    final lyrics = ref.watch(currentLyricsProvider).asData?.value;

    final translationAvailable = lyrics?.hasTranslations ?? false;
    final romanizationAvailable = lyrics?.hasRomanization ?? false;

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '歌词设置',
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            _SyncOffsetControl(
              offset: settings.syncOffset,
              onChanged: controller.setSyncOffset,
            ),
            const SizedBox(height: 4),
            _SettingSwitch(
              icon: Icons.translate_rounded,
              title: '翻译',
              available: translationAvailable,
              unavailableHint: '当前歌词暂无翻译',
              value: settings.showTranslation,
              onChanged: controller.setShowTranslation,
            ),
            _SettingSwitch(
              icon: Icons.record_voice_over_rounded,
              title: '罗马音',
              available: romanizationAvailable,
              unavailableHint: '当前歌词暂无罗马音',
              value: settings.showRomanization,
              onChanged: controller.setShowRomanization,
            ),
          ],
        ),
      ),
    );
  }
}

/// 歌词同步偏移：向右拖动让歌词提前出现，向左则延后。
class _SyncOffsetControl extends StatelessWidget {
  const _SyncOffsetControl({required this.offset, required this.onChanged});

  final Duration offset;
  final ValueChanged<Duration> onChanged;

  /// 可调范围与步进：±3 秒，每 0.1 秒一档。
  static const _minMs = -3000;
  static const _maxMs = 3000;
  static const _stepMs = 100;

  static String _format(int milliseconds) {
    if (milliseconds == 0) {
      return '标准';
    }
    final seconds = (milliseconds.abs() / 1000).toStringAsFixed(1);
    return milliseconds > 0 ? '+$seconds s' : '-$seconds s';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final milliseconds = offset.inMilliseconds.clamp(_minMs, _maxMs);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              '歌词同步',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const Spacer(),
            SizedBox(
              width: 64,
              child: Text(
                _format(milliseconds),
                textAlign: TextAlign.right,
                style: theme.textTheme.labelLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: scheme.primary,
                ),
              ),
            ),
            TextButton(
              onPressed: milliseconds == 0
                  ? null
                  : () => onChanged(Duration.zero),
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: const Text('重置'),
            ),
          ],
        ),
        Slider(
          value: milliseconds.toDouble(),
          min: _minMs.toDouble(),
          max: _maxMs.toDouble(),
          divisions: (_maxMs - _minMs) ~/ _stepMs,
          label: _format(milliseconds),
          onChanged: (value) {
            final snapped = (value / _stepMs).round() * _stepMs;
            onChanged(Duration(milliseconds: snapped.clamp(_minMs, _maxMs)));
          },
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '歌词延后',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              Text(
                '歌词提前',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SettingSwitch extends StatelessWidget {
  const _SettingSwitch({
    required this.icon,
    required this.title,
    required this.available,
    required this.unavailableHint,
    required this.value,
    required this.onChanged,
  });

  final IconData icon;
  final String title;

  /// 当前歌词是否带这类内容；不可用时整行置灰且不可点击。
  final bool available;
  final String unavailableHint;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return SwitchListTile(
      contentPadding: EdgeInsets.zero,
      value: available && value,
      onChanged: available ? onChanged : null,
      secondary: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: available
              ? scheme.primaryContainer
              : scheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(
          icon,
          size: 20,
          color: available
              ? scheme.onPrimaryContainer
              : scheme.onSurfaceVariant.withValues(alpha: 0.5),
        ),
      ),
      title: Text(title),
      subtitle: available ? null : Text(unavailableHint),
    );
  }
}
