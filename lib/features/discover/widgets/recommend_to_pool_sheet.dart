import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/http_headers.dart';
import '../../../shared/widgets/cover_art.dart';
import '../../auth/melo_auth_controller.dart';
import '../../../core/errors/melo_exception.dart';
import '../../search/data/search_models.dart';
import '../../search/data/search_platform.dart';
import '../data/recommendation/pool_recommendation_repository.dart';

/// 推荐抽屉的关闭结果：成功推荐，或删除了自己的推荐。
enum RecommendToPoolResult { recommended, removed }

/// 打开「推荐到歌曲池」底部表单；完成推荐或删除时返回对应结果。
///
/// [initialStatus] 由调用方提前查询并传入，抽屉首帧即按最终状态布局，
/// 避免「检查中 → 已推荐」切换时高度跳变。
Future<RecommendToPoolResult?> showRecommendToPoolSheet(
  BuildContext context, {
  required SearchPlatform platform,
  required SearchSong song,
  PoolRecommendationStatus? initialStatus,
}) {
  return showModalBottomSheet<RecommendToPoolResult>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => _RecommendToPoolSheet(
      platform: platform,
      song: song,
      initialStatus: initialStatus,
    ),
  );
}

class _RecommendToPoolSheet extends ConsumerStatefulWidget {
  const _RecommendToPoolSheet({
    required this.platform,
    required this.song,
    this.initialStatus,
  });

  final SearchPlatform platform;
  final SearchSong song;
  final PoolRecommendationStatus? initialStatus;

  @override
  ConsumerState<_RecommendToPoolSheet> createState() =>
      _RecommendToPoolSheetState();
}

class _RecommendToPoolSheetState extends ConsumerState<_RecommendToPoolSheet> {
  bool _submitting = false;
  bool _checking = false;
  bool _deleting = false;
  bool _alreadyRecommended = false;
  bool _recommendedByMe = false;
  String? _recommendationId;
  String? _error;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialStatus;
    if (initial != null) {
      // 调用方已提前查询：首帧直接使用最终结果，保持抽屉高度稳定。
      _alreadyRecommended = initial.recommended;
      _recommendedByMe = initial.mine;
      _recommendationId = initial.id;
      return;
    }
    // 歌曲池对同一首歌只保留一条有效推荐，未预取时打开表单再确认。
    if (ref.read(meloAuthControllerProvider).isSignedIn) {
      _checkStatus();
    }
  }

  Future<void> _checkStatus() async {
    setState(() {
      _checking = true;
      _error = null;
    });
    try {
      final status = await ref
          .read(poolRecommendationRepositoryProvider)
          .status(platform: widget.platform, trackId: widget.song.id);
      if (!mounted) {
        return;
      }
      setState(() {
        _checking = false;
        _alreadyRecommended = status.recommended;
        _recommendedByMe = status.mine;
        _recommendationId = status.id;
      });
    } catch (_) {
      // 探测失败不阻塞提交，最终由服务端唯一性约束判定。
      if (!mounted) {
        return;
      }
      setState(() => _checking = false);
    }
  }

  Future<void> _submit() async {
    if (_submitting) {
      return;
    }
    if (!ref.read(meloAuthControllerProvider).isSignedIn) {
      setState(() => _error = '请先登录 Melo 账号');
      return;
    }

    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      await ref
          .read(poolRecommendationRepositoryProvider)
          .recommend(platform: widget.platform, song: widget.song);
      if (!mounted) {
        return;
      }
      Navigator.of(context).pop(RecommendToPoolResult.recommended);
    } on MeloException catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _submitting = false;
        // 重复推荐时改为展示歌曲池状态，不再保留可重复点击的提交按钮。
        _error = error.code == 'ALREADY_RECOMMENDED' ? null : error.message;
      });
      if (error.code == 'ALREADY_RECOMMENDED') {
        await _checkStatus();
      }
    } catch (_) {
      if (!mounted) {
        return;
      }
      setState(() {
        _error = '推荐失败，请稍后重试';
        _submitting = false;
      });
    }
  }

  Future<void> _delete() async {
    final id = _recommendationId;
    if (_deleting || id == null) {
      return;
    }
    setState(() {
      _deleting = true;
      _error = null;
    });
    try {
      await ref.read(poolRecommendationRepositoryProvider).delete(id);
      if (!mounted) {
        return;
      }
      Navigator.of(context).pop(RecommendToPoolResult.removed);
    } on MeloException catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _deleting = false;
        _error = error.message;
      });
    } catch (_) {
      if (!mounted) {
        return;
      }
      setState(() {
        _deleting = false;
        _error = '删除失败，请稍后重试';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final auth = ref.watch(meloAuthControllerProvider);
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 4, 20, 20 + bottomInset),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '推荐到歌曲池',
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '推荐后，其他登录用户可能在「随机推荐」里听到这首歌。',
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 16),
            _SongCard(song: widget.song),
            const SizedBox(height: 16),
            if (!auth.isSignedIn)
              _LoginPrompt(
                onLogin: () {
                  final router = GoRouter.of(context);
                  Navigator.of(context).pop();
                  router.push<void>('/settings/account/auth');
                },
              )
            else if (_checking)
              const _PoolStatusCard(
                icon: Icons.hourglass_top_rounded,
                title: '正在确认这首歌是否已被推荐…',
                loading: true,
              )
            else if (_alreadyRecommended) ...[
              _PoolStatusCard(
                icon: Icons.check_circle_outline_rounded,
                title: _recommendedByMe ? '你已经推荐过这首歌' : '这首歌已经被其他用户推荐过',
                subtitle: _recommendedByMe && _recommendationId != null
                    ? '删除后，这首歌会从共享歌曲池中移除。'
                    : '同一首歌在歌曲池中只保留一条推荐。',
              ),
              if (_recommendedByMe && _recommendationId != null) ...[
                if (_error != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    _error!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.error,
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: _deleting ? null : _delete,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: scheme.error,
                    side: BorderSide(
                      color: scheme.error.withValues(alpha: 0.5),
                    ),
                    minimumSize: const Size.fromHeight(46),
                  ),
                  icon: _deleting
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.delete_outline_rounded, size: 18),
                  label: Text(_deleting ? '正在删除…' : '删除我的推荐'),
                ),
              ],
            ] else ...[
              if (_error != null) ...[
                const SizedBox(height: 4),
                Text(
                  _error!,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.error,
                  ),
                ),
              ],
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: _submitting ? null : _submit,
                icon: _submitting
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.send_rounded, size: 18),
                label: Text(_submitting ? '正在推荐…' : '推荐到歌曲池'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _SongCard extends StatelessWidget {
  const _SongCard({required this.song});

  final SearchSong song;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final coverUrl = song.coverUrl;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: SizedBox(
              width: 52,
              height: 52,
              child: coverUrl == null || coverUrl.isEmpty
                  ? const SongCoverFallback()
                  : CachedNetworkImage(
                      imageUrl: coverUrl,
                      httpHeaders: coverImageHeaders,
                      fit: BoxFit.cover,
                      memCacheWidth: 156,
                      placeholder: (context, url) =>
                          ColoredBox(color: scheme.surfaceContainerHighest),
                      errorWidget: (context, url, error) =>
                          const SongCoverFallback(),
                    ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  song.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall,
                ),
                const SizedBox(height: 3),
                Text(
                  song.artist,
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

/// 歌曲池占用状态：检查中或已经有人推荐过时替代推荐表单。
class _PoolStatusCard extends StatelessWidget {
  const _PoolStatusCard({
    required this.icon,
    required this.title,
    this.subtitle,
    this.loading = false,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final subtitle = this.subtitle;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          if (loading)
            const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          else
            Icon(icon, size: 20, color: scheme.primary),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: theme.textTheme.bodyMedium),
                if (subtitle != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _LoginPrompt extends StatelessWidget {
  const _LoginPrompt({required this.onLogin});

  final VoidCallback onLogin;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(
            children: [
              Icon(Icons.lock_outline_rounded, color: scheme.onSurfaceVariant),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  '推荐功能需要登录 Melo 账号',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: onLogin,
          icon: const Icon(Icons.login_rounded, size: 18),
          label: const Text('去登录'),
        ),
      ],
    );
  }
}
