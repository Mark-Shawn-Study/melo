import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/logging/app_logger.dart';
import '../../shared/widgets/circle_icon_button.dart';
import '../../shared/widgets/page_header.dart';
import '../../shared/widgets/placeholder_view.dart';
import '../history/listening_history_controller.dart';
import 'data/library_codec.dart';
import 'data/playlist_cover_storage.dart';
import 'library_models.dart';
import 'playlists_controller.dart';
import 'widgets/entrance_reveal.dart';
import 'widgets/import_online_playlist_sheet.dart';
import 'widgets/playlist_dialogs.dart';
import 'widgets/selectable_song_row.dart';

/// 创建 / 编辑歌单页：顶部封面编辑、名称动画与推荐名。
///
/// 创建模式额外展示「顺便加几首」的最近播放候选；编辑模式在标题栏右侧
/// 提供删除入口，且不展示候选列表。
class PlaylistEditorPage extends ConsumerStatefulWidget {
  const PlaylistEditorPage.create({super.key, this.initialSong})
    : playlistId = null;

  const PlaylistEditorPage.edit({super.key, required this.playlistId})
    : initialSong = null;

  /// 从「加入歌单」弹层进入创建页时预选的歌曲。
  final LibrarySong? initialSong;

  /// 编辑模式下要修改的歌单 id；创建模式为 null。
  final String? playlistId;

  bool get isEditing => playlistId != null;

  @override
  ConsumerState<PlaylistEditorPage> createState() => _PlaylistEditorPageState();
}

class _PlaylistEditorPageState extends ConsumerState<PlaylistEditorPage>
    with SingleTickerProviderStateMixin {
  static const _maxNameLength = LibraryPlaylist.maxTitleLength;
  static const _maxDescriptionLength = LibraryPlaylist.maxDescriptionLength;
  static const _candidateLimit = 30;
  static const _suggestions = ['我喜欢的', '通勤路上', '运动节拍', '深夜电台', '学习专注'];

  final TextEditingController _nameController = TextEditingController();
  final FocusNode _nameFocus = FocusNode();
  final TextEditingController _descriptionController = TextEditingController();
  final FocusNode _descriptionFocus = FocusNode();
  final ImagePicker _picker = ImagePicker();

  /// 以歌曲 key 记录选中项，保持勾选顺序。
  final Map<String, LibrarySong> _selected = {};

  late final AnimationController _shake = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 320),
  );
  late final Animation<double> _shakeOffset = TweenSequence<double>([
    TweenSequenceItem(
      tween: Tween(
        begin: 0.0,
        end: -12.0,
      ).chain(CurveTween(curve: Curves.fastOutSlowIn)),
      weight: 55,
    ),
    TweenSequenceItem(
      tween: Tween(
        begin: -12.0,
        end: 12.0,
      ).chain(CurveTween(curve: Curves.fastOutSlowIn)),
      weight: 75,
    ),
    TweenSequenceItem(
      tween: Tween(
        begin: 12.0,
        end: -7.0,
      ).chain(CurveTween(curve: Curves.fastOutSlowIn)),
      weight: 75,
    ),
    TweenSequenceItem(
      tween: Tween(
        begin: -7.0,
        end: 4.0,
      ).chain(CurveTween(curve: Curves.fastOutSlowIn)),
      weight: 65,
    ),
    TweenSequenceItem(tween: Tween(begin: 4.0, end: 0.0), weight: 55),
  ]).animate(_shake);

  String? _pickedCoverPath;
  bool _submittedEmpty = false;
  bool _saving = false;

  /// 编辑模式下的原始歌单；创建模式为 null。
  LibraryPlaylist? _playlist;

  @override
  void initState() {
    super.initState();
    final playlistId = widget.playlistId;
    if (playlistId != null) {
      final playlist = ref.read(playlistsControllerProvider).byId(playlistId);
      _playlist = playlist;
      _nameController.text = playlist?.title ?? '';
      _descriptionController.text = playlist?.description ?? '';
      _pickedCoverPath = playlist?.coverPath;
    }

    final initial = widget.initialSong;
    if (initial != null) {
      _selected[librarySongKey(initial)] = initial;
    }
    _nameController.addListener(_handleNameChanged);
    _descriptionController.addListener(_handleDescriptionChanged);
    // 编辑时用户多半先看封面和名称，避免一进页面就弹出键盘。
    if (!widget.isEditing) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _nameFocus.requestFocus();
        }
      });
    }
  }

  @override
  void dispose() {
    _nameController.removeListener(_handleNameChanged);
    _nameController.dispose();
    _nameFocus.dispose();
    _descriptionController.removeListener(_handleDescriptionChanged);
    _descriptionController.dispose();
    _descriptionFocus.dispose();
    _shake.dispose();
    super.dispose();
  }

  void _handleNameChanged() {
    setState(() {
      if (_nameController.text.trim().isNotEmpty) {
        _submittedEmpty = false;
      }
    });
  }

  void _handleDescriptionChanged() {
    setState(() {});
  }

  void _handleBack() {
    _nameFocus.unfocus();
    _descriptionFocus.unfocus();
    context.pop();
  }

  Future<void> _pickCover() async {
    try {
      final picked = await _picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 1080,
        maxHeight: 1080,
        imageQuality: 88,
      );
      if (picked == null || !mounted) {
        return;
      }
      setState(() => _pickedCoverPath = picked.path);
    } catch (error, stackTrace) {
      appLogger.e('选择歌单封面失败', error: error, stackTrace: stackTrace);
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('无法打开相册')));
    }
  }

  Future<void> _importOnlinePlaylist() async {
    _nameFocus.unfocus();
    _descriptionFocus.unfocus();
    final playlist = await showImportOnlinePlaylistSheet(context);
    if (playlist == null || !mounted) {
      return;
    }
    context.push<void>(
      '/online-playlists/${playlist.platform.name}',
      extra: playlist,
    );
  }

  void _pickSuggestion(String suggestion) {
    _nameController.text = suggestion;
    _nameController.selection = TextSelection(
      baseOffset: 0,
      extentOffset: suggestion.length,
    );
    _nameFocus.requestFocus();
  }

  void _toggleCandidate(LibrarySong song) {
    final key = librarySongKey(song);
    setState(() {
      if (_selected.containsKey(key)) {
        _selected.remove(key);
      } else {
        _selected[key] = song;
      }
    });
  }

  Future<void> _submit() async {
    final trimmed = _nameController.text.trim();
    if (trimmed.isEmpty) {
      setState(() => _submittedEmpty = true);
      _shake.forward(from: 0);
      return;
    }

    if (_saving) {
      return;
    }

    setState(() => _saving = true);
    _nameFocus.unfocus();
    _descriptionFocus.unfocus();

    final description = _descriptionController.text.trim();
    final playlist = _playlist;
    if (playlist != null) {
      await _saveMeta(playlist, trimmed, description);
      return;
    }

    String? coverPath;
    final picked = _pickedCoverPath;
    if (picked != null) {
      try {
        coverPath = await savePlaylistCover(picked);
      } catch (error, stackTrace) {
        appLogger.e('保存歌单封面失败', error: error, stackTrace: stackTrace);
      }
    }

    final created = await ref
        .read(playlistsControllerProvider.notifier)
        .createWithSongs(
          trimmed,
          _selected.values.toList(),
          description: description,
          coverPath: coverPath,
        );
    if (!mounted) {
      return;
    }
    if (created == null) {
      setState(() => _saving = false);
      _shake.forward(from: 0);
      return;
    }
    // 创建期间用户可能已返回，避免二次 pop。
    final route = ModalRoute.of(context);
    if (route == null || route.isCurrent) {
      context.pop();
    }
  }

  Future<void> _saveMeta(
    LibraryPlaylist playlist,
    String title,
    String description,
  ) async {
    final picked = _pickedCoverPath;
    String? coverPath;
    if (picked != null && picked != playlist.coverPath) {
      try {
        coverPath = await savePlaylistCover(picked);
      } catch (error, stackTrace) {
        appLogger.e('保存歌单封面失败', error: error, stackTrace: stackTrace);
      }
    }

    final updated = await ref
        .read(playlistsControllerProvider.notifier)
        .updateMeta(
          playlist.id,
          title: title,
          description: description,
          coverPath: coverPath,
        );
    if (!mounted) {
      return;
    }
    if (!updated) {
      setState(() => _saving = false);
      _shake.forward(from: 0);
      return;
    }
    context.pop();
  }

  Future<void> _deletePlaylist() async {
    final playlist = _playlist;
    if (playlist == null) {
      return;
    }
    final confirmed = await showDeletePlaylistDialog(
      context,
      playlist: playlist,
    );
    if (!confirmed || !mounted) {
      return;
    }

    await ref.read(playlistsControllerProvider.notifier).remove(playlist.id);
    if (mounted) {
      context.go('/library');
    }
  }

  List<LibrarySong> _buildCandidates() {
    final entries = ref.read(listeningHistoryControllerProvider).entries;
    final keys = <String>{};
    final candidates = <LibrarySong>[];
    final initial = widget.initialSong;
    if (initial != null) {
      keys.add(librarySongKey(initial));
      candidates.add(initial);
    }
    for (final entry in entries) {
      if (candidates.length >= _candidateLimit) {
        break;
      }
      final song = (platform: entry.platform, song: entry.song);
      if (keys.add(librarySongKey(song))) {
        candidates.add(song);
      }
    }
    return candidates;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final editing = widget.isEditing;
    if (!editing) {
      // 监听最近播放，页面停留期间记录变化也能更新候选。
      ref.watch(listeningHistoryControllerProvider);
    }

    final playlist = _playlist;
    if (editing && playlist == null) {
      return Scaffold(
        backgroundColor: scheme.surface,
        body: SafeArea(
          child: Column(
            children: [
              PageHeader(
                title: '编辑歌单',
                horizontalPadding: 20,
                leading: CircleIconButton(
                  icon: Icons.arrow_back_rounded,
                  tooltip: '返回',
                  onPressed: _handleBack,
                ),
              ),
              const Expanded(
                child: PlaceholderView(
                  icon: Icons.queue_music_rounded,
                  title: '歌单不存在',
                  description: '它可能已被删除。',
                ),
              ),
            ],
          ),
        ),
      );
    }

    final name = _nameController.text;
    final trimmed = name.trim();
    // 歌单名称允许重复，唯一标识由系统生成的歌单 ID 承担。
    final errorText = _submittedEmpty && trimmed.isEmpty ? '请输入歌单名称' : null;
    final canSubmit = trimmed.isNotEmpty && !_saving;
    final nearLimit = name.length > _maxNameLength * 3 ~/ 4;
    final candidates = editing ? const <LibrarySong>[] : _buildCandidates();

    return Scaffold(
      backgroundColor: scheme.surface,
      body: SafeArea(
        child: Column(
          children: [
            if (editing)
              PageHeader(
                title: '编辑歌单',
                horizontalPadding: 20,
                leading: CircleIconButton(
                  icon: Icons.arrow_back_rounded,
                  tooltip: '返回',
                  onPressed: _handleBack,
                ),
                action: CircleIconButton(
                  icon: Icons.delete_outline_rounded,
                  tooltip: '删除歌单',
                  foregroundColor: scheme.error,
                  onPressed: _deletePlaylist,
                ),
              )
            else
              EntranceReveal(
                order: 0,
                play: true,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 6, 12, 2),
                  child: Row(
                    children: [
                      CircleIconButton(
                        icon: Icons.arrow_back_rounded,
                        tooltip: '返回',
                        onPressed: _handleBack,
                      ),
                      const Spacer(),
                      CircleIconButton(
                        icon: Icons.link_rounded,
                        tooltip: '导入在线歌单',
                        onPressed: _importOnlinePlaylist,
                      ),
                    ],
                  ),
                ),
              ),
            Expanded(
              child: CustomScrollView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                slivers: [
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(20, 6, 20, 0),
                    sliver: SliverToBoxAdapter(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          EntranceReveal(
                            order: 1,
                            play: true,
                            child: _buildCoverEditor(scheme),
                          ),
                          const SizedBox(height: 22),
                          EntranceReveal(
                            order: 2,
                            play: true,
                            child: _buildNameField(
                              theme,
                              scheme,
                              errorText: errorText,
                              nearLimit: nearLimit,
                            ),
                          ),
                          const SizedBox(height: 16),
                          EntranceReveal(
                            order: 3,
                            play: true,
                            child: _buildSuggestions(trimmed),
                          ),
                          const SizedBox(height: 18),
                          EntranceReveal(
                            order: 4,
                            play: true,
                            child: _buildDescriptionField(theme, scheme),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (!editing) ...[
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(20, 20, 20, 6),
                        child: Row(
                          children: [
                            Text(
                              '顺便加几首？',
                              style: theme.textTheme.labelMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              '来自最近播放 · 可跳过',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: scheme.onSurfaceVariant.withValues(
                                  alpha: 0.6,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (candidates.isEmpty)
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 40),
                          child: Center(
                            child: Text(
                              '最近还没有播放记录',
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: scheme.onSurfaceVariant.withValues(
                                  alpha: 0.7,
                                ),
                              ),
                            ),
                          ),
                        ),
                      )
                    else
                      SliverList.builder(
                        itemCount: candidates.length,
                        itemBuilder: (context, index) {
                          final song = candidates[index];
                          final key = librarySongKey(song);
                          return SelectableSongRow(
                            song: song,
                            selected: _selected.containsKey(key),
                            onTap: () => _toggleCandidate(song),
                          );
                        },
                      ),
                  ],
                  const SliverToBoxAdapter(child: SizedBox(height: 16)),
                ],
              ),
            ),
            _buildActionBar(theme, scheme, canSubmit),
          ],
        ),
      ),
    );
  }

  Widget _buildCoverEditor(ColorScheme scheme) {
    return Center(
      child: Column(
        children: [
          _CoverEditor(imagePath: _pickedCoverPath, onTap: _pickCover),
          const SizedBox(height: 8),
          Text(
            _pickedCoverPath == null ? '点击选择封面' : '点击更换封面',
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }

  Widget _buildNameField(
    ThemeData theme,
    ColorScheme scheme, {
    required String? errorText,
    required bool nearLimit,
  }) {
    final accent = errorText != null ? scheme.error : scheme.primary;
    final counterColor = nearLimit
        ? scheme.primary
        : scheme.onSurfaceVariant.withValues(alpha: 0.7);

    return AnimatedBuilder(
      animation: _shake,
      builder: (context, child) => Transform.translate(
        offset: Offset(_shakeOffset.value, 0),
        child: child,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: _AnimatedCursor(
                  controller: _nameController,
                  focusNode: _nameFocus,
                  color: accent,
                  child: TextField(
                    controller: _nameController,
                    focusNode: _nameFocus,
                    maxLength: _maxNameLength,
                    maxLengthEnforcement: MaxLengthEnforcement.enforced,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => _nameFocus.unfocus(),
                    showCursor: false,
                    cursorColor: Colors.transparent,
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: scheme.onSurface,
                    ),
                    decoration: InputDecoration(
                      isCollapsed: true,
                      border: InputBorder.none,
                      counterText: '',
                      hintText: '给歌单起个名字吧',
                      hintMaxLines: 1,
                      hintStyle: theme.textTheme.headlineMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: scheme.onSurfaceVariant.withValues(alpha: 0.4),
                      ),
                    ),
                  ),
                ),
              ),
              _NameClearButton(
                visible: _nameController.text.isNotEmpty,
                onTap: () {
                  _nameController.clear();
                  _nameFocus.requestFocus();
                },
              ),
            ],
          ),
          AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            curve: const Cubic(0.05, 0.7, 0.1, 1),
            height: 2,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.9),
              borderRadius: BorderRadius.circular(1),
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: AnimatedOpacity(
                  opacity: errorText == null ? 0 : 1,
                  duration: const Duration(milliseconds: 160),
                  child: Row(
                    children: [
                      Icon(
                        Icons.error_outline_rounded,
                        size: 16,
                        color: scheme.error,
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          errorText ?? '',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.error,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Text(
                '${_nameController.text.length}/$_maxNameLength',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: counterColor,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildDescriptionField(ThemeData theme, ColorScheme scheme) {
    final length = _descriptionController.text.length;
    final nearLimit = length > _maxDescriptionLength * 3 ~/ 4;
    final counterColor = nearLimit
        ? scheme.primary
        : scheme.onSurfaceVariant.withValues(alpha: 0.7);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              '歌单描述',
              style: theme.textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w600,
                color: scheme.onSurfaceVariant,
              ),
            ),
            const Spacer(),
            Text(
              '$length/$_maxDescriptionLength',
              style: theme.textTheme.labelSmall?.copyWith(color: counterColor),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(16),
          ),
          child: _AnimatedCursor(
            controller: _descriptionController,
            focusNode: _descriptionFocus,
            color: scheme.primary,
            child: TextField(
              controller: _descriptionController,
              focusNode: _descriptionFocus,
              minLines: 2,
              maxLines: 4,
              maxLength: _maxDescriptionLength,
              maxLengthEnforcement: MaxLengthEnforcement.enforced,
              keyboardType: TextInputType.multiline,
              textInputAction: TextInputAction.newline,
              showCursor: false,
              cursorColor: Colors.transparent,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: scheme.onSurface,
                height: 1.5,
              ),
              decoration: InputDecoration(
                isCollapsed: true,
                border: InputBorder.none,
                counterText: '',
                hintText: '为歌单写一段描述（可选）',
                hintMaxLines: 2,
                hintStyle: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant.withValues(alpha: 0.45),
                  height: 1.5,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSuggestions(String trimmed) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final suggestion in _suggestions)
          _SuggestionPill(
            label: suggestion,
            selected: suggestion.toLowerCase() == trimmed.toLowerCase(),
            onTap: () => _pickSuggestion(suggestion),
          ),
      ],
    );
  }

  Widget _buildActionBar(ThemeData theme, ColorScheme scheme, bool enabled) {
    final container = enabled ? scheme.primary : scheme.surfaceContainerHigh;
    final content = enabled
        ? scheme.onPrimary
        : scheme.onSurfaceVariant.withValues(alpha: 0.5);
    final count = _selected.length;
    final label = widget.isEditing
        ? '保存'
        : (count == 0 ? '创建' : '创建并加入 $count 首');

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: const Cubic(0.05, 0.7, 0.1, 1),
        height: 52,
        decoration: BoxDecoration(
          color: container,
          borderRadius: BorderRadius.circular(26),
        ),
        clipBehavior: Clip.antiAlias,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: _saving ? null : _submit,
            child: Center(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 180),
                reverseDuration: const Duration(milliseconds: 120),
                transitionBuilder: (child, animation) =>
                    FadeTransition(opacity: animation, child: child),
                child: Text(
                  label,
                  key: ValueKey(label),
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: content,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 封面编辑区：150dp、圆角 28、渐变描边与主色阴影，入场弹性放大。
class _CoverEditor extends StatefulWidget {
  const _CoverEditor({required this.imagePath, required this.onTap});

  final String? imagePath;
  final VoidCallback onTap;

  @override
  State<_CoverEditor> createState() => _CoverEditorState();
}

class _CoverEditorState extends State<_CoverEditor> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.6, end: 1),
      duration: const Duration(milliseconds: 520),
      curve: Curves.easeOutBack,
      builder: (context, scale, child) =>
          Transform.scale(scale: scale, child: child),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _pressed = true),
        onTapCancel: () => setState(() => _pressed = false),
        onTapUp: (_) => setState(() => _pressed = false),
        onTap: widget.onTap,
        child: AnimatedScale(
          scale: _pressed ? 0.97 : 1,
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOutCubic,
          child: Container(
            width: 150,
            height: 150,
            padding: const EdgeInsets.all(1),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  scheme.primary.withValues(alpha: 0.4),
                  scheme.outlineVariant.withValues(alpha: 0.3),
                ],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(28),
              boxShadow: [
                BoxShadow(
                  color: scheme.primary.withValues(alpha: 0.35),
                  blurRadius: 24,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(27),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (widget.imagePath != null)
                    Image.file(
                      File(widget.imagePath!),
                      key: ValueKey(widget.imagePath),
                      fit: BoxFit.cover,
                      errorBuilder: (context, error, stackTrace) =>
                          _placeholder(scheme),
                    )
                  else
                    _placeholder(scheme),
                  Positioned(
                    right: 8,
                    bottom: 8,
                    child: Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: scheme.primaryContainer,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.photo_camera_rounded,
                        size: 18,
                        color: scheme.onPrimaryContainer,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _placeholder(ColorScheme scheme) {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [scheme.surfaceContainerHigh, scheme.surfaceContainerHighest],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Center(
        child: Icon(
          Icons.music_note_rounded,
          size: 48,
          color: scheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

class _SuggestionPill extends StatelessWidget {
  const _SuggestionPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    final Color container;
    final Color content;
    if (selected) {
      container = scheme.primary;
      content = scheme.onPrimary;
    } else {
      container = scheme.surfaceContainerHigh;
      content = scheme.onSurfaceVariant;
    }

    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      curve: const Cubic(0.05, 0.7, 0.1, 1),
      decoration: BoxDecoration(
        color: container,
        borderRadius: BorderRadius.circular(999),
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          customBorder: const StadiumBorder(),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Text(
              label,
              maxLines: 1,
              style: Theme.of(context).textTheme.labelLarge
                  ?.copyWith(fontWeight: FontWeight.w600, color: content),
            ),
          ),
        ),
      ),
    );
  }
}

class _NameClearButton extends StatelessWidget {
  const _NameClearButton({required this.visible, required this.onTap});

  final bool visible;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return SizedBox(
      width: 36,
      height: 36,
      child: IgnorePointer(
        ignoring: !visible,
        child: AnimatedOpacity(
          opacity: visible ? 1 : 0,
          duration: Duration(milliseconds: visible ? 160 : 120),
          child: IconButton(
            onPressed: onTap,
            tooltip: '清空',
            padding: EdgeInsets.zero,
            iconSize: 18,
            constraints: const BoxConstraints.tightFor(width: 36, height: 36),
            icon: Icon(Icons.close_rounded, color: scheme.onSurfaceVariant),
          ),
        ),
      ),
    );
  }
}

/// 为输入框叠加呼吸光标：隐藏原生光标，按真实插入符位置绘制。
///
/// 对齐 SPICaMusic 的 AnimatedCursorTextField：透明度 1 → 0.2、900ms、
/// 反向循环；字符间移动使用 90ms 缓动。
class _AnimatedCursor extends StatefulWidget {
  const _AnimatedCursor({
    required this.controller,
    required this.focusNode,
    required this.color,
    required this.child,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final Color color;
  final Widget child;

  @override
  State<_AnimatedCursor> createState() => _AnimatedCursorState();
}

class _AnimatedCursorState extends State<_AnimatedCursor>
    with SingleTickerProviderStateMixin {
  final GlobalKey _stackKey = GlobalKey();
  late final AnimationController _breath = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );
  late final Animation<double> _opacity = Tween<double>(
    begin: 1,
    end: 0.2,
  ).animate(CurvedAnimation(parent: _breath, curve: Curves.easeInOut));

  Rect? _caret;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_scheduleSync);
    widget.focusNode.addListener(_handleFocusChanged);
    if (widget.focusNode.hasFocus) {
      _breath.repeat(reverse: true);
      _scheduleSync();
    }
  }

  @override
  void didUpdateWidget(covariant _AnimatedCursor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_scheduleSync);
      widget.controller.addListener(_scheduleSync);
    }
    if (oldWidget.focusNode != widget.focusNode) {
      oldWidget.focusNode.removeListener(_handleFocusChanged);
      widget.focusNode.addListener(_handleFocusChanged);
    }
    _scheduleSync();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _scheduleSync();
  }

  @override
  void dispose() {
    widget.controller.removeListener(_scheduleSync);
    widget.focusNode.removeListener(_handleFocusChanged);
    _breath.dispose();
    super.dispose();
  }

  void _handleFocusChanged() {
    if (widget.focusNode.hasFocus) {
      if (!_breath.isAnimating) {
        _breath.repeat(reverse: true);
      }
    } else {
      _breath.stop();
      _breath.value = 1;
    }
    _scheduleSync();
  }

  void _scheduleSync() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _syncCaret();
      }
    });
  }

  void _syncCaret() {
    final stackContext = _stackKey.currentContext;
    final stackBox = stackContext?.findRenderObject();
    if (stackBox is! RenderBox || !stackBox.hasSize) {
      return;
    }

    if (!widget.focusNode.hasFocus) {
      if (_caret != null) {
        setState(() => _caret = null);
      }
      return;
    }

    final editable = _findRenderEditable(stackContext!);
    if (editable == null || !editable.hasSize) {
      return;
    }

    final text = widget.controller.text;
    final selection = widget.controller.selection;
    final offset = (selection.isValid ? selection.extentOffset : text.length)
        .clamp(0, text.length);
    final rect = editable.getLocalRectForCaret(TextPosition(offset: offset));
    final topLeft = stackBox.globalToLocal(
      editable.localToGlobal(rect.topLeft),
    );
    final next = Rect.fromLTWH(topLeft.dx, topLeft.dy, rect.width, rect.height);
    if (_caret == next) {
      return;
    }
    setState(() => _caret = next);
  }

  static RenderEditable? _findRenderEditable(BuildContext context) {
    RenderEditable? result;

    void visit(Element element) {
      if (result != null) {
        return;
      }
      final renderObject = element.renderObject;
      if (renderObject is RenderEditable) {
        result = renderObject;
        return;
      }
      element.visitChildren(visit);
    }

    context.visitChildElements(visit);
    return result;
  }

  @override
  Widget build(BuildContext context) {
    final caret = _caret;

    return Stack(
      key: _stackKey,
      clipBehavior: Clip.hardEdge,
      children: [
        widget.child,
        if (caret != null)
          AnimatedPositioned(
            duration: const Duration(milliseconds: 90),
            curve: Curves.easeOutCubic,
            left: caret.left,
            top: caret.top,
            width: 2,
            height: caret.height,
            child: IgnorePointer(
              child: FadeTransition(
                opacity: _opacity,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: widget.color,
                    borderRadius: BorderRadius.circular(1),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
