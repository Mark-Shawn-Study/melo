import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/device_info.dart';

/// 设备页的「播放路径」卡片，样式对齐 PixelPlayer 的设备能力页。
class PlaybackPathCard extends StatelessWidget {
  const PlaybackPathCard({super.key, required this.info});

  final PlaybackPathInfo? info;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    final sampleRate = info?.sampleRateHz;
    final framesPerBuffer = info?.framesPerBuffer;
    final formats = info?.offloadFormats ?? const <String>[];
    final outputs = info?.outputs ?? const <AudioOutputRoute>[];
    final totalRam = _formatBytes(info?.totalRamBytes);
    final outputCount = math.min(outputs.length, 5);

    return _CapabilityCard(
      title: '播放路径',
      icon: Icons.speaker_rounded,
      children: [
        _InfoTileRow(
          tiles: [
            _InfoTile(
              label: '采样率',
              value: sampleRate == null ? '--' : '$sampleRate Hz',
              supporting: framesPerBuffer == null
                  ? null
                  : '每个缓冲区 $framesPerBuffer 帧',
            ),
            _InfoTile(
              label: 'Hi-Fi PCM 浮点',
              value: _yesNo(info?.pcmFloatSupported),
              supporting: '32 位浮点输出路径',
            ),
          ],
        ),
        _InfoTileRow(
          tiles: [
            _InfoTile(
              label: '低延迟支持',
              value: _yesNo(info?.lowLatencySupported),
              supporting: 'Pro Audio 支持: ${_yesNo(info?.proAudioSupported)}',
            ),
            _InfoTile(
              label: '内存',
              value: _formatBytes(info?.availableRamBytes),
              supporting: info?.totalRamBytes == null
                  ? null
                  : '可用（总计 $totalRam）',
            ),
          ],
        ),
        Text(
          '支持硬件卸载的格式',
          style: textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w600,
            color: scheme.onSurface,
          ),
        ),
        if (formats.isEmpty)
          Text(
            '没有压缩格式报告支持硬件卸载 (hardware offload)。',
            style: textTheme.bodyMedium?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          )
        else
          _ChipRow(chips: formats),
        Text(
          '检测到的输出',
          style: textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w600,
            color: scheme.onSurface,
          ),
        ),
        if (outputs.isEmpty)
          Text(
            'Android 未报告任何输出路由。',
            style: textTheme.bodyMedium?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          )
        else
          Column(
            children: [
              for (var index = 0; index < outputCount; index++) ...[
                if (index > 0) const SizedBox(height: 8),
                _OutputRouteRow(route: outputs[index]),
              ],
            ],
          ),
        Divider(height: 1, color: scheme.outlineVariant.withValues(alpha: 0.4)),
        _InfoTileRow(
          tiles: [
            _InfoTile(
              label: 'ExoPlayer 引擎',
              value: info?.engineVersion ?? '--',
              supporting: 'just_audio 音频引擎',
              icon: Icons.memory_rounded,
            ),
          ],
        ),
      ],
    );
  }
}

/// 设备页的「设备信息」卡片：两列键值对。
class DeviceInfoCard extends StatelessWidget {
  const DeviceInfoCard({super.key, required this.entries});

  final List<DeviceInfoEntry> entries;

  @override
  Widget build(BuildContext context) {
    final rows = <List<DeviceInfoEntry>>[];
    for (var index = 0; index < entries.length; index += 2) {
      rows.add(entries.sublist(index, math.min(index + 2, entries.length)));
    }

    return _CapabilityCard(
      title: '设备信息',
      icon: Icons.info_outline_rounded,
      children: [
        for (var index = 0; index < rows.length; index++) ...[
          if (index > 0) const SizedBox(height: 8),
          _InfoTileRow(
            tiles: [
              for (final entry in rows[index])
                _InfoTile(label: entry.label, value: entry.value),
            ],
          ),
        ],
      ],
    );
  }
}

/// 统一的能力卡片外壳：圆形图标 + 标题 + 内容。
class _CapabilityCard extends StatelessWidget {
  const _CapabilityCard({
    required this.title,
    required this.icon,
    required this.children,
  });

  final String title;
  final IconData icon;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Material(
      color: scheme.surfaceContainer,
      borderRadius: BorderRadius.circular(24),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: scheme.secondaryContainer,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    icon,
                    size: 24,
                    color: scheme.onSecondaryContainer,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    title,
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            for (final child in children) ...[
              const SizedBox(height: 10),
              child,
            ],
          ],
        ),
      ),
    );
  }
}

/// 一行两列的信息块，两个块等高；单块时右侧留空保持半宽。
class _InfoTileRow extends StatelessWidget {
  const _InfoTileRow({required this.tiles});

  final List<Widget> tiles;

  @override
  Widget build(BuildContext context) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: tiles.first),
          if (tiles.length > 1) ...[
            const SizedBox(width: 8),
            Expanded(child: tiles[1]),
          ] else
            const Spacer(),
        ],
      ),
    );
  }
}

/// 信息块：标签、主值，可选说明与行内图标。
class _InfoTile extends StatelessWidget {
  const _InfoTile({
    required this.label,
    required this.value,
    this.supporting,
    this.icon,
  });

  final String label;
  final String value;
  final String? supporting;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Container(
      constraints: const BoxConstraints(minHeight: 86),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (icon != null) ...[
                Icon(icon, size: 16, color: scheme.onSurfaceVariant),
                const SizedBox(width: 6),
              ],
              Flexible(
                child: Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            value,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          if (supporting != null) ...[
            const SizedBox(height: 2),
            Text(
              supporting!,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// 格式胶囊：最多展示 3 个，其余折叠为「还有 +N 个」。
class _ChipRow extends StatelessWidget {
  const _ChipRow({required this.chips});

  final List<String> chips;

  @override
  Widget build(BuildContext context) {
    final visibleCount = math.min(chips.length, 3);

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (var index = 0; index < visibleCount; index++)
          _TonalChip(text: chips[index]),
        if (chips.length > visibleCount)
          _TonalChip(text: '还有 +${chips.length - visibleCount} 个'),
      ],
    );
  }
}

class _TonalChip extends StatelessWidget {
  const _TonalChip({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.labelMedium?.copyWith(
          fontWeight: FontWeight.w500,
          color: scheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// 检测到的输出路由：图标 + 设备名 + 分类。
class _OutputRouteRow extends StatelessWidget {
  const _OutputRouteRow({required this.route});

  final AudioOutputRoute route;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Icon(
            route.category == AudioOutputCategory.builtIn
                ? Icons.speaker_rounded
                : Icons.headphones_rounded,
            size: 20,
            color: scheme.onSurfaceVariant,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  route.name.isEmpty ? '输出设备' : route.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: scheme.onSurface,
                  ),
                ),
                Text(
                  route.category.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

String _yesNo(bool? value) {
  return switch (value) {
    true => '是',
    false => '否',
    null => '--',
  };
}

String _formatBytes(int? bytes) {
  if (bytes == null || bytes <= 0) {
    return '--';
  }
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  var value = bytes.toDouble();
  var unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit += 1;
  }
  final digits = unit == 0 || value >= 100 ? 0 : 1;
  return '${value.toStringAsFixed(digits)} ${units[unit]}';
}
