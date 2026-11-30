import 'package:flutter/material.dart';

import '../../../shared/widgets/circle_icon_button.dart';
import '../../../shared/widgets/page_header.dart';
import 'library_items.dart';

/// 本地 / 在线歌单详情页共用的标题栏。
class PlaylistPageTopBar extends StatelessWidget {
  const PlaylistPageTopBar({
    super.key,
    required this.onBack,
    this.title = '歌单',
    this.action,
  });

  final VoidCallback onBack;
  final String title;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return PageHeader(
      title: title,
      horizontalPadding: 20,
      leading: CircleIconButton(
        onPressed: onBack,
        tooltip: '返回',
        icon: Icons.arrow_back_rounded,
      ),
      action: action,
    );
  }
}

/// 歌单详情页共用的头部：封面、标题、播放全部与右侧圆形操作。
class PlaylistDetailHeader extends StatelessWidget {
  const PlaylistDetailHeader({
    super.key,
    required this.title,
    required this.songCount,
    required this.creatorLabel,
    required this.action,
    this.description = '',
    this.coverUrl,
    this.coverPath,
    this.onPlayAll,
    this.note,
  });

  final String title;
  final int songCount;

  /// 「来自 xx」中的创建者：本人、平台名称或 Melo。
  final String creatorLabel;

  /// 歌单描述；为空时不占位。
  final String description;

  /// 右侧圆形按钮：本地歌单为「添加歌曲」，在线歌单为「排序」。
  final Widget action;

  final String? coverUrl;
  final String? coverPath;
  final VoidCallback? onPlayAll;

  /// 播放按钮下方的补充说明，例如未登录平台导致部分歌曲不可播放。
  final String? note;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 96,
                height: 96,
                child: LibraryCover(
                  url: coverUrl,
                  filePath: coverPath,
                  radius: 20,
                  icon: Icons.queue_music_rounded,
                  neutralFallback: true,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: scheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '来自$creatorLabel',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (description.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              description,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant.withValues(alpha: 0.85),
                height: 1.45,
              ),
            ),
          ],
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: onPlayAll,
                  icon: const Icon(Icons.play_arrow_rounded),
                  label: Text('播放全部$songCount首'),
                ),
              ),
              const SizedBox(width: 8),
              action,
            ],
          ),
          if (note != null && note!.isNotEmpty) ...[
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Icon(
                    Icons.lock_outline_rounded,
                    size: 14,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    note!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                      height: 1.4,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
