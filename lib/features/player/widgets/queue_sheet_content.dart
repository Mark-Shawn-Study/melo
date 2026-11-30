import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/haptics/app_haptics.dart';
import '../../../shared/widgets/expressive_scroll_bar.dart';
import '../player_controller.dart';
import 'queue_entry_tile.dart';

/// 队列抽屉内容：头部、可重排列表、侧边进度指示器与右下角定位按钮。
class QueueSheetContent extends ConsumerStatefulWidget {
  const QueueSheetContent({
    super.key,
    required this.onSheetDragStart,
    required this.onSheetDragUpdate,
    required this.onSheetDragEnd,
  });

  final VoidCallback onSheetDragStart;
  final ValueChanged<double> onSheetDragUpdate;
  final ValueChanged<double> onSheetDragEnd;

  @override
  ConsumerState<QueueSheetContent> createState() => _QueueSheetContentState();
}

class _QueueSheetContentState extends ConsumerState<QueueSheetContent> {
  static const _itemExtent = 80.0;

  final _scrollController = ScrollController();

  var _scrollbarVisible = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      _scrollToCurrent(
        ref.read(playerControllerProvider).queueIndex,
        initial: true,
      );
    });
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToCurrent(int index, {bool initial = false}) {
    if (!_scrollController.hasClients || index < 0) {
      return;
    }
    final position = _scrollController.position;
    final target = (6 + index * _itemExtent).clamp(
      0.0,
      position.maxScrollExtent,
    );
    final distance = (target - position.pixels).abs();
    if (initial || distance > _itemExtent * 20) {
      _scrollController.jumpTo(target);
    } else {
      _scrollController.animateTo(
        target,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
      );
    }
  }

  /// 点击队列项起播；无法播放时保持当前歌曲并提示原因。
  Future<void> _playAt(int index) async {
    final started = await ref
        .read(playerControllerProvider.notifier)
        .playQueueIndex(index);
    if (started || !mounted) {
      return;
    }
    final message = ref.read(playerControllerProvider).error;
    if (message == null) {
      return;
    }
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _confirmClear() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('清空队列'),
        content: const Text('队列将只保留当前正在播放的歌曲。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('清空'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      ref.read(playerControllerProvider.notifier).clearQueue();
    }
  }

  @override
  Widget build(BuildContext context) {
    final queue = ref.watch(
      playerControllerProvider.select((state) => state.queue),
    );
    final currentIndex = ref.watch(
      playerControllerProvider.select((state) => state.queueIndex),
    );
    final isPlaying = ref.watch(
      playerControllerProvider.select((state) => state.isPlaying),
    );
    final isLoading = ref.watch(
      playerControllerProvider.select((state) => state.isLoading),
    );
    final scheme = Theme.of(context).colorScheme;

    ref.listen<int>(
      playerControllerProvider.select((state) => state.queueIndex),
      (previous, next) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            _scrollToCurrent(next);
          }
        });
      },
    );

    return Column(
      children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onVerticalDragStart: (_) => widget.onSheetDragStart(),
          onVerticalDragUpdate: (details) =>
              widget.onSheetDragUpdate(details.delta.dy),
          onVerticalDragEnd: (details) =>
              widget.onSheetDragEnd(details.primaryVelocity ?? 0),
          onVerticalDragCancel: () => widget.onSheetDragEnd(0),
          child: _QueueHeader(
            count: queue.length,
            canClear: currentIndex >= 0 && queue.length > 1,
            onClear: () {
              AppHaptics.selectionClick();
              _confirmClear();
            },
          ),
        ),
        Expanded(
          child: Stack(
            children: [
              Positioned.fill(
                child: _buildList(
                  context,
                  queue,
                  currentIndex,
                  isPlaying,
                  isLoading,
                ),
              ),
              Positioned(
                right: 20,
                bottom: MediaQuery.paddingOf(context).bottom + 16,
                child: FloatingActionButton(
                  onPressed: currentIndex < 0
                      ? null
                      : () {
                          AppHaptics.selectionClick();
                          _scrollToCurrent(currentIndex, initial: true);
                        },
                  tooltip: '定位当前歌曲',
                  backgroundColor: scheme.tertiaryContainer,
                  foregroundColor: scheme.onTertiaryContainer,
                  elevation: 6,
                  child: const Icon(Icons.my_location_rounded, size: 24),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildList(
    BuildContext context,
    List<QueueEntry> queue,
    int currentIndex,
    bool isPlaying,
    bool isLoading,
  ) {
    final scheme = Theme.of(context).colorScheme;

    return ClipRRect(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
      child: ColoredBox(
        color: scheme.surfaceContainerHigh,
        child: queue.isEmpty
            ? const _EmptyQueue()
            : Stack(
                children: [
                  Positioned.fill(
                    child: ReorderableListView.builder(
                      scrollController: _scrollController,
                      buildDefaultDragHandles: false,
                      itemExtent: _itemExtent,
                      padding: EdgeInsets.only(
                        top: 6,
                        right: _scrollbarVisible ? 26 : 0,
                        bottom: 96 + MediaQuery.paddingOf(context).bottom,
                      ),
                      itemCount: queue.length,
                      onReorderItem: (oldIndex, newIndex) => ref
                          .read(playerControllerProvider.notifier)
                          .reorderQueue(oldIndex, newIndex),
                      proxyDecorator: (child, index, animation) {
                        return AnimatedBuilder(
                          animation: animation,
                          builder: (context, child) => Transform.scale(
                            scale: 1 + 0.015 * animation.value,
                            child: child,
                          ),
                          child: child,
                        );
                      },
                      itemBuilder: (context, index) {
                        final entry = queue[index];
                        final isCurrent = index == currentIndex;
                        final canRemove = index > currentIndex;
                        final canReorder = index != currentIndex;

                        return Padding(
                          key: ValueKey(entry.uid),
                          padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                          child: QueueEntryTile(
                            entry: entry,
                            isCurrent: isCurrent,
                            isPlaying: isPlaying && isCurrent,
                            isLoading: isLoading && isCurrent,
                            canRemove: canRemove,
                            onTap: () => _playAt(index),
                            onRemove: () => ref
                                .read(playerControllerProvider.notifier)
                                .removeQueueAt(index),
                            dragHandle: canReorder
                                ? GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onTap: () {},
                                    child: ReorderableDragStartListener(
                                      index: index,
                                      child: Listener(
                                        onPointerDown: (_) =>
                                            AppHaptics.selectionClick(),
                                        child: Icon(
                                          Icons.drag_indicator_rounded,
                                          size: 20,
                                          color: scheme.onSurfaceVariant,
                                        ),
                                      ),
                                    ),
                                  )
                                : null,
                          ),
                        );
                      },
                    ),
                  ),
                  Positioned(
                    top: 24,
                    right: 14,
                    bottom: MediaQuery.paddingOf(context).bottom + 88,
                    child: ExpressiveScrollBar(
                      controller: _scrollController,
                      itemExtent: _itemExtent,
                      itemCount: queue.length,
                      onScrollableChanged: (visible) {
                        if (!mounted || visible == _scrollbarVisible) {
                          return;
                        }
                        setState(() => _scrollbarVisible = visible);
                      },
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

class _QueueHeader extends StatelessWidget {
  const _QueueHeader({
    required this.count,
    required this.canClear,
    required this.onClear,
  });

  final int count;
  final bool canClear;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final topInset = MediaQuery.paddingOf(context).top;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, topInset + 10, 20, 12),
      child: Column(
        children: [
          Container(
            width: 42,
            height: 4,
            decoration: BoxDecoration(
              color: scheme.onSurface.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '播放队列',
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      count <= 0 ? '队列为空' : '$count 首歌曲',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: FilledButton.tonalIcon(
                  onPressed: canClear ? onClear : null,
                  icon: const Icon(Icons.clear_all_rounded, size: 18),
                  label: const Text('清空队列'),
                  style: FilledButton.styleFrom(
                    backgroundColor: scheme.surfaceContainerHighest.withValues(
                      alpha: 0.88,
                    ),
                    foregroundColor: scheme.onSurfaceVariant,
                    disabledBackgroundColor: scheme.surfaceContainerHighest
                        .withValues(alpha: 0.4),
                    disabledForegroundColor: scheme.onSurfaceVariant.withValues(
                      alpha: 0.4,
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    visualDensity: VisualDensity.compact,
                    textStyle: theme.textTheme.labelLarge,
                    shape: const StadiumBorder(),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _EmptyQueue extends StatelessWidget {
  const _EmptyQueue();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.queue_music_rounded,
              size: 36,
              color: scheme.onSurfaceVariant,
            ),
            const SizedBox(height: 12),
            Text(
              '队列为空',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '从搜索结果或最近播放开始播放',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
