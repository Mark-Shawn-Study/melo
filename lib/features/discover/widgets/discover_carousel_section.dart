import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../shared/m3e/multi_browse_carousel.dart';
import '../data/discover_carousel_models.dart';
import '../data/discover_carousel_repository.dart';
import 'daily_podcast_section.dart';
import 'random_recommendation_section.dart';

/// 首页轮播区：位于「你的 REM」与「听歌数据」之间。
///
/// 显隐、分页、卡片数据与点击动作全部来自 [discoverCarouselConfigProvider]：
/// 服务端可通过 OTA 关闭整个区域，或增减轮播页与卡片。
/// 「每日播客」固定插在第一页轮播之后，「随机推荐」插在第二页之后；
/// 轮播关闭时两个栏目仍然保留。
class DiscoverCarouselSection extends ConsumerWidget {
  const DiscoverCarouselSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = ref.watch(discoverCarouselConfigProvider);

    return config.when(
      data: (config) => _buildContent(context, config),
      loading: () => const _PodcastOnly(),
      error: (error, stackTrace) => const _PodcastOnly(),
    );
  }

  Widget _buildContent(BuildContext context, DiscoverCarouselConfig config) {
    final pages = [
      for (final page in config.pages)
        if (page.items.isNotEmpty) page,
    ];
    if (!config.enabled || pages.isEmpty) {
      return const _PodcastOnly();
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 24),
      child: Column(
        children: [
          for (var index = 0; index < pages.length; index++) ...[
            if (index > 0) const SizedBox(height: 12),
            MultiBrowseCarousel(
              key: ValueKey(pages[index].id),
              itemCount: pages[index].items.length,
              initialIndex: pages[index].initialIndex,
              horizontalPadding: 14,
              itemBuilder: (context, itemIndex) {
                final item = pages[index].items[itemIndex];
                return _CarouselCard(
                  item: item,
                  onTap: () => _runAction(context, item.action),
                );
              },
            ),
            if (index == 0) ...[
              const SizedBox(height: 20),
              const DailyPodcastSection(),
            ],
            if (index == 1) ...[
              const SizedBox(height: 20),
              const RandomRecommendationSection(),
            ],
          ],
          if (pages.length == 1) ...[
            const SizedBox(height: 20),
            const RandomRecommendationSection(),
          ],
        ],
      ),
    );
  }

  /// 执行服务端下发的点击动作；未知或空目标按无动作处理。
  void _runAction(BuildContext context, DiscoverCarouselAction action) {
    switch (action.type) {
      case DiscoverCarouselActionType.none:
        return;
      case DiscoverCarouselActionType.route:
        final target = action.target;
        if (target == null) {
          return;
        }
        context.push<void>(target);
    }
  }
}

/// 轮播不可用时的占位：保留「每日播客」与「随机推荐」，避免栏目随轮播一起消失。
class _PodcastOnly extends StatelessWidget {
  const _PodcastOnly();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DailyPodcastSection(),
          SizedBox(height: 20),
          RandomRecommendationSection(),
        ],
      ),
    );
  }
}

class _CarouselCard extends StatelessWidget {
  const _CarouselCard({required this.item, required this.onTap});

  final DiscoverCarouselItem item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: LayoutBuilder(
        builder: (context, constraints) {
          // 小项只展示封面；宽度增大时文字与蒙层平滑浮现。
          final t = ((constraints.maxWidth - 84) / 56).clamp(0.0, 1.0);
          final reveal = t * t * (3 - 2 * t);
          // 按卡片实际宽度解码，避免大图占满内存。
          final cacheWidth =
              (constraints.maxWidth * MediaQuery.devicePixelRatioOf(context))
                  .round()
                  .clamp(160, 720);
          // 只有成为焦点的大卡片才响应点击动作，小卡片点击仍是切换焦点。
          final actionable =
              reveal > 0.99 &&
              item.action.type != DiscoverCarouselActionType.none;

          final content = Stack(
            fit: StackFit.expand,
            children: [
              ColoredBox(color: scheme.surfaceContainerHigh),
              CachedNetworkImage(
                imageUrl: item.imageUrl,
                fit: BoxFit.cover,
                memCacheWidth: cacheWidth,
                fadeInDuration: const Duration(milliseconds: 220),
                placeholder: (context, url) =>
                    ColoredBox(color: scheme.surfaceContainerHigh),
                errorWidget: (context, url, error) => ColoredBox(
                  color: scheme.surfaceContainerHigh,
                  child: Icon(
                    Icons.music_note_rounded,
                    size: 32,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
              Positioned.fill(
                child: Opacity(
                  opacity: reveal,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: const [0.3, 1],
                        colors: [
                          scheme.surface.withValues(alpha: 0),
                          scheme.surface.withValues(alpha: 0.92),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 10,
                top: 10,
                child: Opacity(
                  opacity: reveal,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: scheme.primaryContainer,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      item.tag,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: scheme.onPrimaryContainer,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 14,
                right: 14,
                bottom: 12,
                child: Opacity(
                  opacity: reveal,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium?.copyWith(
                          color: scheme.onSurface,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        item.subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );

          return Semantics(
            button: actionable,
            image: !actionable,
            label: actionable
                ? '${item.tag}，${item.title}，${item.subtitle}'
                : '${item.title} · ${item.subtitle}',
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: actionable ? onTap : null,
              child: content,
            ),
          );
        },
      ),
    );
  }
}
