import 'dart:async';
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/diagnostics/lyrics_diagnostics.dart';
import '../../core/network/http_headers.dart';
import '../../shared/haptics/app_haptics.dart';
import '../../shared/widgets/circle_icon_button.dart';
import '../search/data/search_models.dart';
import '../settings/settings_controller.dart';
import 'data/lyrics/lyric_interlude.dart';
import 'data/lyrics_models.dart';
import 'lyrics_controller.dart';
import 'player_controller.dart';
import 'widgets/interlude_dots.dart';
import 'widgets/karaoke_lyric_line.dart';
import 'widgets/lyrics_clock.dart';
import 'widgets/lyrics_motion.dart';
import 'widgets/lyrics_settings_sheet.dart';
import 'widgets/wave_progress_slider.dart';

/// 歌词页：样式对齐 PixelPlayer 的歌词界面。
///
/// 歌词来自各平台（网易云 YRC / QQ QRC / 酷狗 KRC），逐字歌词在当前行
/// 使用卡拉 OK 扫描；播放开始时已并行预取歌词，加载中显示加载态。
class LyricsPage extends ConsumerStatefulWidget {
  const LyricsPage({
    super.key,
    this.coverImage,
    this.coverRotating = true,
    this.showModeLabels = true,
  });

  /// 离线宣传图渲染时注入的本地封面；正常运行时为 null，走网络加载。
  final ImageProvider? coverImage;

  /// 封面是否旋转；宣传图渲染时关闭，保持封面摆正。
  final bool coverRotating;

  /// 是否显示「逐行 / 静态」文案；宣传图渲染时保留空白按钮。
  final bool showModeLabels;

  @override
  ConsumerState<LyricsPage> createState() => _LyricsPageState();
}

class _LyricsPageState extends ConsumerState<LyricsPage> {
  var _synced = true;

  /// 歌词同步控件是否显示在页面上。
  var _syncControlsVisible = false;

  void _setSynced(bool value) {
    if (_synced == value) {
      return;
    }
    setState(() {
      _synced = value;
      if (!value) {
        // 静态歌词没有时间轴，同步控制不再有意义。
        _syncControlsVisible = false;
      }
    });
  }

  /// 打开歌词设置抽屉；同步控件已显示时，「更多」只负责收起控件。
  void _handleMorePressed() {
    if (_syncControlsVisible) {
      setState(() => _syncControlsVisible = false);
      return;
    }
    final hasLyrics = ref.read(currentLyricsProvider).asData?.value != null;
    showLyricsSettingsSheet(
      context,
      showSyncAction: _synced && hasLyrics,
      onShowSyncControls: () => setState(() => _syncControlsVisible = true),
    );
  }

  void _seekTo(Duration position) {
    LyricsDiagnostics.key('lyrics.tap', {
      'targetMs': position.inMilliseconds,
      'positionMs': ref.read(playerPositionProvider).value.inMilliseconds,
    });
    ref.read(playerControllerProvider.notifier).seek(position);
  }

  @override
  Widget build(BuildContext context) {
    final track = ref.watch(
      playerControllerProvider.select((state) => state.track),
    );
    final lyricsAsync = ref.watch(currentLyricsProvider);
    final lyrics = lyricsAsync.asData?.value;
    final showTranslation = ref.watch(
      lyricsDisplaySettingsProvider.select(
        (settings) => settings.showTranslation,
      ),
    );
    final showRomanization = ref.watch(
      lyricsDisplaySettingsProvider.select(
        (settings) => settings.showRomanization,
      ),
    );
    final syncOffset = ref.watch(
      lyricsDisplaySettingsProvider.select((settings) => settings.syncOffset),
    );
    final coverRotationEnabled = ref.watch(
      settingsControllerProvider.select(
        (settings) => settings.lyricsCoverRotation,
      ),
    );
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final colors = _LyricsColors.from(scheme);

    return ClipRRect(
      borderRadius: BorderRadius.circular(32),
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
          statusBarBrightness: isDark ? Brightness.dark : Brightness.light,
          systemNavigationBarColor: scheme.primaryContainer,
          systemNavigationBarIconBrightness: isDark
              ? Brightness.light
              : Brightness.dark,
        ),
        child: Scaffold(
          backgroundColor: colors.container,
          body: track == null
              ? const _EmptyLyrics()
              : SafeArea(
                  child: Column(
                    children: [
                      Expanded(
                        child: Stack(
                          children: [
                            Positioned.fill(
                              child: lyrics == null
                                  ? _LyricsPlaceholder(
                                      loading: lyricsAsync.isLoading,
                                      colors: colors,
                                    )
                                  : _LyricsBody(
                                      lyrics: lyrics,
                                      synced: _synced,
                                      colors: colors,
                                      onSeek: _seekTo,
                                      showTranslation: showTranslation,
                                      showRomanization: showRomanization,
                                      syncOffset: syncOffset,
                                    ),
                            ),
                            Positioned.fill(
                              child: IgnorePointer(
                                child: _TopFade(colors: colors),
                              ),
                            ),
                            Positioned.fill(
                              child: IgnorePointer(
                                child: _BottomFade(colors: colors),
                              ),
                            ),
                            Positioned(
                              top: 4,
                              left: 18,
                              right: 18,
                              child: Align(
                                alignment: Alignment.topLeft,
                                child: _TrackHeader(
                                  track: track,
                                  colors: colors,
                                  coverImage: widget.coverImage,
                                  coverRotating:
                                      widget.coverRotating &&
                                      coverRotationEnabled,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      _LyricsControls(
                        colors: colors,
                        synced: _synced,
                        syncControlsVisible: _syncControlsVisible,
                        showModeLabels: widget.showModeLabels,
                        onSyncedChanged: _setSynced,
                        onMore: _handleMorePressed,
                      ),
                    ],
                  ),
                ),
        ),
      ),
    );
  }
}

/// 歌词页配色：与 PixelPlayer 的 `lyricsSheetColors` 一致。
class _LyricsColors {
  const _LyricsColors({
    required this.container,
    required this.content,
    required this.controlContainer,
    required this.controlContent,
    required this.accent,
    required this.accentContent,
    required this.playPauseContainer,
    required this.playPauseContent,
    required this.syncButtonContainer,
    required this.syncButtonContent,
  });

  factory _LyricsColors.from(ColorScheme scheme) {
    return _LyricsColors(
      container: scheme.primaryContainer,
      content: scheme.onPrimaryContainer,
      controlContainer: scheme.surfaceContainerLowest,
      controlContent: scheme.onSurface,
      accent: scheme.primary,
      accentContent: scheme.onPrimary,
      playPauseContainer: scheme.tertiaryFixedDim,
      playPauseContent: scheme.onTertiaryFixed,
      syncButtonContainer: scheme.secondaryFixedDim,
      syncButtonContent: scheme.onSecondaryFixed,
    );
  }

  final Color container;
  final Color content;
  final Color controlContainer;
  final Color controlContent;
  final Color accent;
  final Color accentContent;
  final Color playPauseContainer;
  final Color playPauseContent;
  final Color syncButtonContainer;
  final Color syncButtonContent;
}

class _EmptyLyrics extends StatelessWidget {
  const _EmptyLyrics();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '暂无播放内容',
            style: Theme.of(context).textTheme.titleMedium
                ?.copyWith(color: colors.onPrimaryContainer),
          ),
          const SizedBox(height: 12),
          TextButton(
            onPressed: () => Navigator.of(context).maybePop(),
            child: const Text('返回'),
          ),
        ],
      ),
    );
  }
}

/// 顶部的歌曲信息胶囊：旋转封面 + 歌名歌手 + 播放律动。
class _TrackHeader extends ConsumerWidget {
  const _TrackHeader({
    required this.track,
    required this.colors,
    this.coverImage,
    this.coverRotating = true,
  });

  final SearchSong track;
  final _LyricsColors colors;
  final ImageProvider? coverImage;
  final bool coverRotating;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final playing = ref.watch(
      playerControllerProvider.select((state) => state.isPlaying),
    );

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: MediaQuery.sizeOf(context).width - 36,
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.controlContainer,
          borderRadius: BorderRadius.circular(40),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(6, 6, 18, 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _RotatingCover(
                url: track.coverUrl,
                image: coverImage,
                playing: playing,
                rotating: coverRotating,
                size: 54,
                fallback: colors.controlContent,
              ),
              const SizedBox(width: 10),
              Flexible(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      track.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: colors.controlContent,
                      ),
                    ),
                    Text(
                      track.artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.controlContent.withValues(alpha: 0.7),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              _PlayingBars(playing: playing, color: colors.accent),
            ],
          ),
        ),
      ),
    );
  }
}

/// 像唱片一样旋转的圆形封面，暂停时停在当前角度。
class _RotatingCover extends StatefulWidget {
  const _RotatingCover({
    required this.url,
    required this.playing,
    required this.size,
    required this.fallback,
    this.image,
    this.rotating = true,
  });

  final String? url;
  final ImageProvider? image;
  final bool playing;
  final bool rotating;
  final double size;
  final Color fallback;

  @override
  State<_RotatingCover> createState() => _RotatingCoverState();
}

class _RotatingCoverState extends State<_RotatingCover>
    with SingleTickerProviderStateMixin {
  late final AnimationController _rotation = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 8),
  );

  @override
  void initState() {
    super.initState();
    if (widget.playing && widget.rotating) {
      _rotation.repeat();
    }
  }

  @override
  void didUpdateWidget(covariant _RotatingCover oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.playing == oldWidget.playing &&
        widget.rotating == oldWidget.rotating) {
      return;
    }
    if (widget.playing && widget.rotating) {
      _rotation.repeat();
    } else {
      _rotation.stop();
      if (!widget.rotating) {
        _rotation.value = 0;
      }
    }
  }

  @override
  void dispose() {
    _rotation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final url = widget.url;
    final image = widget.image;
    final cacheWidth = (widget.size * MediaQuery.devicePixelRatioOf(context))
        .round();

    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: RotationTransition(
        turns: _rotation,
        child: ClipOval(
          child: image != null
              ? Image(image: image, fit: BoxFit.cover)
              : url == null || url.isEmpty
              ? ColoredBox(
                  color: widget.fallback.withValues(alpha: 0.12),
                  child: Icon(
                    Icons.music_note_rounded,
                    size: widget.size * 0.45,
                    color: widget.fallback.withValues(alpha: 0.6),
                  ),
                )
              : CachedNetworkImage(
                  imageUrl: url,
                  httpHeaders: coverImageHeaders,
                  fit: BoxFit.cover,
                  memCacheWidth: cacheWidth,
                  placeholder: (context, _) => ColoredBox(
                    color: widget.fallback.withValues(alpha: 0.12),
                  ),
                  errorWidget: (context, _, _) => ColoredBox(
                    color: widget.fallback.withValues(alpha: 0.12),
                    child: Icon(
                      Icons.music_note_rounded,
                      size: widget.size * 0.45,
                      color: widget.fallback.withValues(alpha: 0.6),
                    ),
                  ),
                ),
        ),
      ),
    );
  }
}

/// 播放中指示：三根错相起伏的竖条，暂停时静止。
///
/// 尺寸、颜色与节奏对齐 SPICaMusic 的 `PlayingBarsIndicator`。
class _PlayingBars extends StatefulWidget {
  const _PlayingBars({required this.playing, required this.color});

  final bool playing;
  final Color color;

  @override
  State<_PlayingBars> createState() => _PlayingBarsState();
}

class _PlayingBarsState extends State<_PlayingBars>
    with TickerProviderStateMixin {
  /// 暂停时的静止高度。
  static const _restHeights = [8.0, 13.0, 6.0];

  /// 三根竖条各自往返一次的时间，依次拉长形成错相。
  static const _durations = [
    Duration(milliseconds: 420),
    Duration(milliseconds: 550),
    Duration(milliseconds: 680),
  ];

  static const _minHeight = 4.0;
  static const _maxHeight = 14.0;

  late final List<AnimationController> _controllers = [
    for (final duration in _durations)
      AnimationController(vsync: this, duration: duration),
  ];

  @override
  void initState() {
    super.initState();
    if (widget.playing) {
      _run();
    }
  }

  @override
  void didUpdateWidget(covariant _PlayingBars oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.playing == oldWidget.playing) {
      return;
    }
    if (widget.playing) {
      _run();
    } else {
      for (final controller in _controllers) {
        controller.stop();
      }
    }
  }

  @override
  void dispose() {
    for (final controller in _controllers) {
      controller.dispose();
    }
    super.dispose();
  }

  void _run() {
    for (final controller in _controllers) {
      controller.repeat(reverse: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 16,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (var index = 0; index < _controllers.length; index++) ...[
            if (index > 0) const SizedBox(width: 2),
            AnimatedBuilder(
              animation: _controllers[index],
              builder: (context, _) {
                final height = widget.playing
                    ? _minHeight +
                          (_maxHeight - _minHeight) *
                              Curves.fastOutSlowIn.transform(
                                _controllers[index].value,
                              )
                    : _restHeights[index];
                return Container(
                  width: 3,
                  height: height,
                  decoration: BoxDecoration(
                    color: widget.color,
                    borderRadius: BorderRadius.circular(2),
                  ),
                );
              },
            ),
          ],
        ],
      ),
    );
  }
}

class _LyricsBody extends StatefulWidget {
  const _LyricsBody({
    required this.lyrics,
    required this.synced,
    required this.colors,
    required this.onSeek,
    required this.showTranslation,
    required this.showRomanization,
    required this.syncOffset,
  });

  final Lyrics lyrics;
  final bool synced;
  final _LyricsColors colors;
  final ValueChanged<Duration> onSeek;
  final bool showTranslation;
  final bool showRomanization;
  final Duration syncOffset;

  @override
  State<_LyricsBody> createState() => _LyricsBodyState();
}

class _LyricsBodyState extends State<_LyricsBody>
    with TickerProviderStateMixin {
  /// 展开稍慢、收起稍快，配合高度与透明度过渡。
  static const _expandDuration = Duration(milliseconds: 300);
  static const _collapseDuration = Duration(milliseconds: 220);
  static const _revealCurve = Curves.easeOutCubic;

  late final AnimationController _translationReveal;
  late final AnimationController _romanizationReveal;

  @override
  void initState() {
    super.initState();
    _translationReveal = AnimationController(
      vsync: this,
      duration: _expandDuration,
      value: widget.showTranslation ? 1 : 0,
    );
    _romanizationReveal = AnimationController(
      vsync: this,
      duration: _expandDuration,
      value: widget.showRomanization ? 1 : 0,
    );
  }

  @override
  void didUpdateWidget(covariant _LyricsBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.lyrics, widget.lyrics)) {
      // 换歌时不做展开动画，直接与当前开关对齐。
      _translationReveal
        ..stop()
        ..value = widget.showTranslation ? 1 : 0;
      _romanizationReveal
        ..stop()
        ..value = widget.showRomanization ? 1 : 0;
      return;
    }
    _animateReveal(
      _translationReveal,
      expanded: widget.showTranslation,
      wasExpanded: oldWidget.showTranslation,
    );
    _animateReveal(
      _romanizationReveal,
      expanded: widget.showRomanization,
      wasExpanded: oldWidget.showRomanization,
    );
  }

  void _animateReveal(
    AnimationController controller, {
    required bool expanded,
    required bool wasExpanded,
  }) {
    if (expanded == wasExpanded) {
      return;
    }
    controller.animateTo(
      expanded ? 1 : 0,
      duration: expanded ? _expandDuration : _collapseDuration,
      curve: _revealCurve,
    );
  }

  @override
  void dispose() {
    _translationReveal.dispose();
    _romanizationReveal.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.lyrics.lines.isEmpty) {
      return Center(
        child: Text(
          '无歌词',
          style: TextStyle(color: widget.colors.content.withValues(alpha: 0.6)),
        ),
      );
    }

    if (!widget.synced) {
      return _PlainLyricsView(
        lines: widget.lyrics.lines,
        fontSize: 20,
        colors: widget.colors,
        translationReveal: _translationReveal,
        romanizationReveal: _romanizationReveal,
      );
    }
    return _SyncedLyricsView(
      lines: widget.lyrics.lines,
      fontSize: 22,
      colors: widget.colors,
      onSeek: widget.onSeek,
      syncOffset: widget.syncOffset,
      translationReveal: _translationReveal,
      romanizationReveal: _romanizationReveal,
    );
  }
}

/// 歌词加载中或暂不可用时的占位。
class _LyricsPlaceholder extends StatelessWidget {
  const _LyricsPlaceholder({required this.loading, required this.colors});

  final bool loading;
  final _LyricsColors colors;

  @override
  Widget build(BuildContext context) {
    if (!loading) {
      return Center(
        child: Text(
          '无歌词',
          style: TextStyle(
            color: colors.content.withValues(alpha: 0.6),
            fontSize: 16,
          ),
        ),
      );
    }

    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: colors.content.withValues(alpha: 0.55),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            '歌词加载中…',
            style: TextStyle(
              color: colors.content.withValues(alpha: 0.55),
              fontSize: 14,
            ),
          ),
        ],
      ),
    );
  }
}

/// 逐行歌词：跟随播放位置高亮并自动居中，点击可跳转。
///
/// 激活时间比第一个词提前最多 600ms（但不早于上一行最后一个词结束），
/// 让滚动与缩放先到位，字到才开始扫光；扫光本身由歌词行内的连续前沿绘制。
class _SyncedLyricsView extends ConsumerStatefulWidget {
  const _SyncedLyricsView({
    required this.lines,
    required this.fontSize,
    required this.colors,
    required this.onSeek,
    required this.syncOffset,
    required this.translationReveal,
    required this.romanizationReveal,
  });

  final List<LyricLine> lines;
  final double fontSize;
  final _LyricsColors colors;
  final ValueChanged<Duration> onSeek;
  final Duration syncOffset;
  final Animation<double> translationReveal;
  final Animation<double> romanizationReveal;

  @override
  ConsumerState<_SyncedLyricsView> createState() => _SyncedLyricsViewState();
}

class _SyncedLyricsViewState extends ConsumerState<_SyncedLyricsView>
    with TickerProviderStateMixin {
  /// 顶部留白要避开歌曲信息胶囊。
  static const _topPadding = 130.0;
  static const _bottomPadding = 110.0;

  /// 当前行在视口中的位置（略高于正中）。
  static const _highlightOffset = 32.0;

  /// 停止翻阅后延迟恢复模糊，避免松手瞬间画面突然变糊。
  static const _blurRestoreDelay = Duration(milliseconds: 1200);

  /// 模糊本身的渐变时长：收起略快，恢复更缓。
  static const _blurOutDuration = Duration(milliseconds: 240);
  static const _blurInDuration = Duration(milliseconds: 420);

  /// 行激活相对第一个词的提前量。
  static const _activationLead = Duration(milliseconds: 600);

  /// 滚动结束后允许恢复自动对齐的等待时间，对齐 AMLL 的 500ms。
  static const _autoAlignResumeDelay = Duration(milliseconds: 500);

  final _scroll = ScrollController();
  final _viewportKey = GlobalKey();
  final _lineKeys = <int, GlobalKey>{};

  late final LyricsClock _clock;
  late final LyricsMotion _motion;
  late final AnimationController _blurFade;

  /// 位置是高频广播；只有行索引变化时才重建歌词列表。
  late final ValueNotifier<Duration> _position;
  late final Listenable _lineAnimation;

  /// 当前激活行。远处行不监听 motion 的逐帧通知，但必须在激活行切换后
  /// 重新判断自己属于近行还是远行，否则首次进入会一直停留在远行状态。
  late final ValueNotifier<int> _activeLine;

  /// 远处行的模糊系数，按 1/8 量化后再广播：
  /// 既保留模糊渐隐/渐显的观感，又避免每帧重建大量行。
  late final ValueNotifier<double> _blurFactor;

  /// 只为当前行附近的歌词创建独立图层，避免逐字扫描牵连整页重绘。
  static const _boundaryWindow = 16;

  List<Duration> _activationStarts = const [];
  List<LyricInterlude> _interludes = const [];

  /// 当前所在间奏的锚点行；null 表示不在间奏中。
  int? _activeInterludeAnchor;
  bool _playing = false;
  Duration? _maxDuration;
  var _currentIndex = -1;
  var _lastIndex = -1;
  var _dragging = false;
  var _blurSuspended = false;
  Timer? _blurTimer;
  var _hasAligned = false;

  /// 用户手动滚动后自动对齐是否处于挂起状态。
  ///
  /// 与 AMLL 的 `isAutoAlignSuspended` 对齐：滚动期间以及滚动结束后
  /// 500ms 内的焦点变化都不移动视口，直到下一次焦点切换才恢复跟随。
  var _autoAlignSuspended = false;
  DateTime? _scrollEndedAt;

  /// 上一次位置流的时间戳，用于识别播放中的跳转。
  Duration? _lastStreamedPosition;

  /// 当前行索引；单独用 notifier 下发，避免行切换时重建整棵歌词列表。
  late final ValueNotifier<int> _currentLine;

  static var _buildCount = 0;
  static var _lastBuildLogMs = 0;

  void _noteBuild() {
    _buildCount++;
    final now = DateTime.now().millisecondsSinceEpoch;
    if (now - _lastBuildLogMs < 1000) {
      return;
    }
    LyricsDiagnostics.log('view.build.rate', {'count': _buildCount});
    _buildCount = 0;
    _lastBuildLogMs = now;
  }

  /// 译文/罗马音展开期间每帧都会改变行高；这里用绘制期位移把激活行锚在
  /// 动画开始时的视口位置。滚动位置全程不动，因此不会出现滚动抖动。
  final _shiftKey = GlobalKey();
  double? _revealAnchorTop;
  int _revealAnchorIndex = -1;
  var _revealFinishScheduled = false;

  @override
  void initState() {
    super.initState();
    _activationStarts = _computeActivationStarts(widget.lines);
    _interludes = computeLyricInterludes(
      lines: widget.lines,
      activationStarts: _activationStarts,
    );
    _maxDuration = widget.lines.isEmpty ? null : widget.lines.last.end;
    _position = ref.read(playerPositionProvider);
    _clock = LyricsClock(
      vsync: this,
      // 逐帧读取播放器真实位置，与 AMLL 的逐帧 currentTime 推送一致。
      sampler: () => ref.read(playerControllerProvider.notifier).livePosition,
    );
    // 先按播放器实时位置落位一次，避免首帧从位置流的旧值开始；
    // 此时还没有监听器，不会在 initState 里触发 setState。
    _clock.sync(playing: false, max: _maxDuration);
    _clock.addListener(_handleClockChanged);
    _motion = LyricsMotion(vsync: this)
      ..settle(widget.lines.length, activeIndex: -1);
    _blurFade = AnimationController(
      vsync: this,
      duration: _blurInDuration,
      value: 1,
    );
    _lineAnimation = Listenable.merge([_motion, _blurFade]);
    _activeLine = ValueNotifier<int>(_motion.activeIndex);
    _motion.addListener(_handleMotionChanged);
    _blurFactor = ValueNotifier<double>(1);
    _blurFade.addListener(_handleBlurFadeChanged);
    _position.addListener(_handlePositionChanged);
    final initialPosition = _clock.value + widget.syncOffset;
    final initialInterlude = interludeAt(_interludes, initialPosition);
    _activeInterludeAnchor = initialInterlude?.anchorIndex;
    _currentIndex = initialInterlude != null
        ? -1
        : _indexAt(widget.lines, _activationStarts, initialPosition);
    _currentLine = ValueNotifier<int>(_currentIndex);
    _lastIndex = _currentIndex;
    _motion.settle(widget.lines.length, activeIndex: _currentIndex);
    if (_currentIndex >= 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _alignTo(_currentIndex);
        }
      });
    } else if (initialInterlude != null && initialInterlude.anchorIndex >= 0) {
      // 从中途打开歌词页且正处在间奏时，把视口对齐到间奏锚点行。
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _alignTo(initialInterlude.anchorIndex, activeIndex: -1);
        }
      });
    }
    SchedulerBinding.instance.addTimingsCallback(_handleFrameTimings);
    LyricsDiagnostics.key('view.init', {
      'lines': widget.lines.length,
      'clockMs': _clock.value.inMilliseconds,
      'positionMs': _position.value.inMilliseconds,
      'index': _currentIndex,
      'firstLineMs': widget.lines.isEmpty
          ? null
          : widget.lines.first.start.inMilliseconds,
    });
    widget.translationReveal.addListener(_handleRevealTick);
    widget.romanizationReveal.addListener(_handleRevealTick);
  }

  /// 计算每行的激活时间：最多提前 600ms，且不早于上一行最后一个词结束。
  static List<Duration> _computeActivationStarts(List<LyricLine> lines) {
    final result = <Duration>[];
    for (var index = 0; index < lines.length; index++) {
      final line = lines[index];
      final raw = line.start - _activationLead;
      final safe = index > 0
          ? lyricNaturalEnd(lines[index - 1])
          : Duration.zero;
      var activation = raw > safe ? raw : safe;
      if (activation < Duration.zero) {
        activation = Duration.zero;
      }
      if (activation > line.start) {
        activation = line.start;
      }
      result.add(activation);
    }
    return result;
  }

  /// 播放位置变化时校准时钟；行索引由时钟逐帧推进。
  void _handlePositionChanged() {
    final previous = _lastStreamedPosition;
    final current = _position.value;
    _lastStreamedPosition = current;
    _clock.sync(playing: _playing, max: _maxDuration);
    // 位置流约 5Hz，正常推进的单次间隔远小于 1 秒；超过阈值视为跳转。
    final jumped =
        previous != null &&
        (current - previous).abs() > const Duration(seconds: 1);
    LyricsDiagnostics.trace('view.pos', {
      'positionMs': current.inMilliseconds,
      'clockMs': _clock.value.inMilliseconds,
      'jumped': jumped,
    });
    if (jumped) {
      // 跳转播放进度时立即恢复自动对齐并重新定位焦点，对齐 AMLL 的
      // `isTimeJumped -> resetScroll`。
      _autoAlignSuspended = false;
      _scrollEndedAt = null;
      _updateCurrentIndex(_clock.value + widget.syncOffset, force: true);
      return;
    }
    _updateCurrentIndex(_clock.value + widget.syncOffset);
  }

  /// 时钟每帧推进后更新行索引。
  void _handleClockChanged() {
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      return;
    }
    _updateCurrentIndex(_clock.value + widget.syncOffset);
  }

  /// 记录明显超时的帧，区分 UI 构建和 GPU 光栅化。
  void _handleFrameTimings(List<FrameTiming> timings) {
    if (!LyricsDiagnostics.active) {
      return;
    }
    for (final timing in timings) {
      final totalMs = timing.totalSpan.inMilliseconds;
      if (totalMs < 24) {
        continue;
      }
      LyricsDiagnostics.log('frame.time', {
        'totalMs': totalMs,
        'buildMs': timing.buildDuration.inMilliseconds,
        'rasterMs': timing.rasterDuration.inMilliseconds,
        'vsyncMs': timing.vsyncOverhead.inMilliseconds,
      });
    }
  }

  void _updateCurrentIndex(Duration position, {bool force = false}) {
    final rawIndex = _indexAt(widget.lines, _activationStarts, position);
    final interlude = interludeAt(_interludes, position);
    // 间奏期间没有高亮行，三点动画成为焦点。
    final index = interlude == null ? rawIndex : -1;
    final interludeAnchor = interlude?.anchorIndex;
    final focusChanged =
        index != _currentIndex || interludeAnchor != _activeInterludeAnchor;
    if (!focusChanged && !force) {
      return;
    }
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _updateCurrentIndex(_clock.value + widget.syncOffset, force: force);
        }
      });
      return;
    }
    _activeInterludeAnchor = interludeAnchor;
    if (focusChanged) {
      final line = index >= 0 && index < widget.lines.length
          ? widget.lines[index]
          : null;
      LyricsDiagnostics.log('view.index', {
        'from': _currentIndex,
        'to': index,
        'clockMs': position.inMilliseconds,
        'syncOffsetMs': widget.syncOffset.inMilliseconds,
        'rawPosMs': _position.value.inMilliseconds,
        'lineStartMs': line?.start.inMilliseconds,
        'lineEndMs': line?.end.inMilliseconds,
        'interludeStartMs': interlude?.start.inMilliseconds,
        'interludeEndMs': interlude?.end.inMilliseconds,
        'text': line?.text,
      });
    }
    _currentIndex = index;
    _lastIndex = index;

    // 用户刚滚动过：焦点仍然跟着播放更新高亮，但视口暂时不跟随；
    // 等下一次焦点切换且滚动结束满 500ms 后再恢复自动对齐。
    final suspended = _autoAlignSuspended;
    final resume = suspended && _canResumeAutoAlign && index >= 0;
    if (resume) {
      _autoAlignSuspended = false;
      _scrollEndedAt = null;
    }
    final skipScroll = suspended && !resume;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      final target = _currentIndex;
      // 行内 painter 的 active 与行级 alpha/滚动必须同帧切换。
      // 先切 active、下一帧才启动 motion 会让新行以“激活遮罩 + 非激活
      // 透明度”画一帧，看起来就是一次颜色闪变。
      _currentLine.value = target;
      if (target >= 0) {
        if (skipScroll || _dragging || _autoAlignSuspended) {
          // 视口不跟随，但高亮与行级动效必须切到新行。
          _motion.begin(
            lineCount: widget.lines.length,
            activeIndex: target,
            scrollDelta: 0,
          );
        } else {
          _alignTo(target);
        }
      } else if (interlude != null) {
        _alignToInterlude(interlude);
      }
    });
  }

  /// 播放进入间奏：去掉高亮并对齐到锚点行或首行之前的空位。
  void _alignToInterlude(LyricInterlude interlude) {
    // 拖动中或自动对齐挂起时不做滚动对齐，但行级高亮必须切走，
    // 否则上一行会一直保持全亮。
    if (!_dragging && !_autoAlignSuspended && interlude.anchorIndex >= 0) {
      _alignTo(interlude.anchorIndex, activeIndex: -1);
      return;
    }
    _deactivateLines();
  }

  void _deactivateLines() {
    _motion.begin(
      lineCount: widget.lines.length,
      activeIndex: -1,
      scrollDelta: 0,
    );
  }

  /// 把连续的模糊渐变量量化成少量档位，显著减少远处行的重建次数。
  void _handleBlurFadeChanged() {
    final next = (_blurFade.value * 8).roundToDouble() / 8;
    if (next != _blurFactor.value) {
      _blurFactor.value = next;
    }
  }

  /// 激活行变化时通知所有行重新判断距离；motion 的逐帧通知在这里被
  /// ValueNotifier 的等值判断吸收，不会引起额外重建。
  void _handleMotionChanged() {
    _activeLine.value = _motion.activeIndex;
  }

  @override
  void didUpdateWidget(covariant _SyncedLyricsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.syncOffset != widget.syncOffset) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _handlePositionChanged();
        }
      });
    }
    if (identical(oldWidget.lines, widget.lines)) {
      return;
    }
    // 换歌后行数与内容都变了，旧的行级动效与定位状态全部失效。
    _lineKeys.clear();
    _lastIndex = -1;
    _hasAligned = false;
    _autoAlignSuspended = false;
    _scrollEndedAt = null;
    _lastStreamedPosition = null;
    _activationStarts = _computeActivationStarts(widget.lines);
    _interludes = computeLyricInterludes(
      lines: widget.lines,
      activationStarts: _activationStarts,
    );
    final position = _clock.value + widget.syncOffset;
    final initialInterlude = interludeAt(_interludes, position);
    _activeInterludeAnchor = initialInterlude?.anchorIndex;
    _currentIndex = initialInterlude != null
        ? -1
        : _indexAt(widget.lines, _activationStarts, position);
    _lastIndex = _currentIndex;
    _maxDuration = widget.lines.isEmpty ? null : widget.lines.last.end;
    LyricsDiagnostics.key('view.lyrics', {
      'lines': widget.lines.length,
      'index': _currentIndex,
      'clockMs': _clock.value.inMilliseconds,
    });
    _resetRevealAnchor();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      // 与行级 motion/滚动同帧切换，避免新歌词第一帧出现 active 与
      // 行透明度不一致的闪变。
      _currentLine.value = _currentIndex;
      if (_currentIndex >= 0) {
        _alignTo(_currentIndex);
      } else if (initialInterlude != null &&
          initialInterlude.anchorIndex >= 0) {
        _alignTo(initialInterlude.anchorIndex, activeIndex: -1);
      } else {
        _motion.settle(widget.lines.length, activeIndex: -1);
      }
    });
  }

  @override
  void dispose() {
    _position.removeListener(_handlePositionChanged);
    _blurFade.removeListener(_handleBlurFadeChanged);
    _blurFactor.dispose();
    _motion.removeListener(_handleMotionChanged);
    _activeLine.dispose();
    widget.translationReveal.removeListener(_handleRevealTick);
    widget.romanizationReveal.removeListener(_handleRevealTick);
    _blurTimer?.cancel();
    _blurFade.dispose();
    _clock.removeListener(_handleClockChanged);
    _clock.dispose();
    SchedulerBinding.instance.removeTimingsCallback(_handleFrameTimings);
    _currentLine.dispose();
    _motion.dispose();
    _scroll.dispose();
    super.dispose();
  }

  static int _indexAt(
    List<LyricLine> lines,
    List<Duration> activationStarts,
    Duration position,
  ) {
    var low = 0;
    var high = lines.length - 1;
    var result = -1;
    while (low <= high) {
      final middle = (low + high) ~/ 2;
      if (activationStarts[middle] <= position) {
        result = middle;
        low = middle + 1;
      } else {
        high = middle - 1;
      }
    }
    return result;
  }

  /// 滚动通知可能在布局阶段派发，此时直接 setState 会触发断言，
  /// 因此推迟到帧末再重建。
  void _rebuild() {
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          setState(() {});
        }
      });
      return;
    }
    setState(() {});
  }

  void _setDragging(bool value) {
    if (_dragging == value) {
      return;
    }
    _dragging = value;
    _rebuild();
  }

  void _setBlurSuspended(bool value) {
    if (_blurSuspended == value) {
      return;
    }
    _blurSuspended = value;
    // 模糊本身做渐变，由动画驱动各行的重绘，无需重建整页。
    _blurFade.animateTo(
      value ? 0 : 1,
      duration: value ? _blurOutDuration : _blurInDuration,
      curve: Curves.easeOutCubic,
    );
  }

  /// 开始手动翻阅：立即关闭模糊，并挂起自动对齐。
  void _onScrollStarted() {
    // 拖动优先：先把当前的绘制期补偿折算回滚动位置，避免手势开始时跳动。
    if (_revealAnchorTop != null) {
      _finishReveal();
    }
    _blurTimer?.cancel();
    _blurTimer = null;
    _autoAlignSuspended = true;
    _scrollEndedAt = null;
    _setDragging(true);
    _setBlurSuspended(true);
  }

  /// 结束手动翻阅：记录结束时刻。自动对齐要等下一次焦点切换且滚动结束
  /// 满 500ms 才恢复；模糊仍按原来的延迟单独恢复。
  void _onScrollEnded() {
    _scrollEndedAt = DateTime.now();
    _setDragging(false);
    _blurTimer?.cancel();
    _blurTimer = Timer(_blurRestoreDelay, () {
      _blurTimer = null;
      if (mounted) {
        _setBlurSuspended(false);
      }
    });
  }

  /// 滚动结束已满自动对齐的恢复等待时间。
  bool get _canResumeAutoAlign {
    final endedAt = _scrollEndedAt;
    return endedAt != null &&
        DateTime.now().difference(endedAt) >= _autoAlignResumeDelay;
  }

  /// 译文/罗马音展开或收起时，所有行的高度都会连续变化。这里只在动画开始时
  /// 记下激活行的视口位置，之后交给绘制期位移逐帧补偿：滚动位置全程不变，
  /// 不会出现“追帧”式的抖动，动画结束后再把位移折算回滚动位置。
  void _handleRevealTick() {
    final anchorTop = _revealAnchorTop;
    if (anchorTop != null) {
      if (!widget.translationReveal.isAnimating &&
          !widget.romanizationReveal.isAnimating) {
        _scheduleFinishReveal();
      }
      return;
    }
    if (!_hasAligned || _lastIndex < 0 || _dragging || !_scroll.hasClients) {
      return;
    }
    final bounds = _lineBounds(_lastIndex);
    if (bounds == null) {
      return;
    }
    setState(() {
      _revealAnchorTop = bounds.top;
      _revealAnchorIndex = _lastIndex;
    });
  }

  void _scheduleFinishReveal() {
    if (_revealFinishScheduled) {
      return;
    }
    _revealFinishScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _revealFinishScheduled = false;
      _finishReveal();
    });
  }

  /// 动画结束：把绘制期位移折算回真实的滚动位置，再关闭补偿。
  /// 位移在跳转的同一帧清零，因此视觉上没有任何跳动。
  void _finishReveal() {
    if (!mounted || _revealAnchorTop == null) {
      return;
    }
    final renderObject = _shiftKey.currentContext?.findRenderObject();
    final shift = renderObject is _RenderLyricsShift ? renderObject.shift : 0.0;
    if (_scroll.hasClients && shift.abs() > 0.5) {
      final target = (_scroll.offset - shift).clamp(
        0.0,
        _scroll.position.maxScrollExtent,
      );
      if ((target - _scroll.offset).abs() > 0.5) {
        _scroll.jumpTo(target);
      }
    }
    if (renderObject is _RenderLyricsShift) {
      renderObject.resetShift();
    }
    setState(_clearRevealAnchor);
  }

  double get _currentRevealShift {
    final renderObject = _shiftKey.currentContext?.findRenderObject();
    return renderObject is _RenderLyricsShift ? renderObject.shift : 0;
  }

  void _clearRevealAnchor() {
    _revealAnchorTop = null;
    _revealAnchorIndex = -1;
  }

  void _resetRevealAnchor() {
    if (_revealAnchorTop == null) {
      return;
    }
    setState(_clearRevealAnchor);
  }

  /// 歌词行在视口中的顶部位置与未缩放高度；未布局时为 null。
  ({double top, double height})? _lineBounds(int index) {
    final viewport = _viewportKey.currentContext?.findRenderObject();
    final box = _lineKeys[index]?.currentContext?.findRenderObject();
    if (viewport is! RenderBox || box is! RenderBox) {
      return null;
    }
    final top = box.localToGlobal(Offset.zero, ancestor: viewport).dy;
    return (top: top, height: box.size.height);
  }

  void _alignTo(int index, {int? activeIndex}) {
    if (_dragging || index < 0 || index >= widget.lines.length) {
      return;
    }
    if (!_scroll.hasClients) {
      return;
    }
    // 新目标行接管定位，停止把滚动锚在旧行上。
    final revealShift = _currentRevealShift;
    _resetRevealAnchor();

    final viewportBox = _viewportKey.currentContext?.findRenderObject();
    final lineBox = _lineKeys[index]?.currentContext?.findRenderObject();
    if (viewportBox is! RenderBox || lineBox is! RenderBox) {
      return;
    }

    final lineTop = lineBox
        .localToGlobal(Offset.zero, ancestor: viewportBox)
        .dy;
    final targetCenter =
        viewportBox.size.height / 2 -
        _highlightOffset -
        lineBox.size.height / 2;
    // 行位置包含绘制期补偿，换算回真实滚动位置时要扣掉它。
    final offset = (_scroll.offset + lineTop - revealShift - targetCenter)
        .clamp(0.0, _scroll.position.maxScrollExtent);

    // 第一次定位（例如中途打开歌词页）直接跳到当前行，之后才做滚动动效。
    if (!_hasAligned) {
      _hasAligned = true;
      _scroll.jumpTo(offset);
      LyricsDiagnostics.log('view.align', {
        'index': index,
        'first': true,
        'lineTop': lineTop,
        'offset': offset,
        'scrollOffset': _scroll.offset,
        'clockMs': _clock.value.inMilliseconds,
      });
      _motion.settle(widget.lines.length, activeIndex: activeIndex ?? index);
      return;
    }

    // 列表立即跳到目标位置，各行先抵消这段位移再带错峰补间回落，
    // 因此视觉上仍是平滑移动，且下方歌词会从更远处飞入。
    // 绘制期补偿在跳转同时撤掉，视觉位移要把它一并计入。
    final delta = offset - _scroll.offset;
    final visualDelta = delta + revealShift;
    LyricsDiagnostics.log('view.align', {
      'index': index,
      'first': false,
      'lineTop': lineTop,
      'targetCenter': targetCenter,
      'offset': offset,
      'delta': delta,
      'visualDelta': visualDelta,
      'scrollOffset': _scroll.offset,
      'clockMs': _clock.value.inMilliseconds,
    });
    _scroll.jumpTo(offset);

    final viewportHeight = _scroll.position.viewportDimension;
    if (visualDelta.abs() > viewportHeight) {
      LyricsDiagnostics.log('view.align.settle', {
        'index': index,
        'visualDelta': visualDelta,
        'viewportHeight': viewportHeight,
      });
      _motion.settle(widget.lines.length, activeIndex: activeIndex ?? index);
      return;
    }

    _motion.begin(
      lineCount: widget.lines.length,
      activeIndex: activeIndex ?? index,
      scrollDelta: visualDelta,
    );
  }

  Widget _buildInterludeDots(LyricInterlude interlude) {
    return LyricInterludeDots(
      key: ValueKey(interlude.start),
      interlude: interlude,
      clock: _clock,
      color: widget.colors.content,
      fontSize: widget.fontSize,
      timeOffset: widget.syncOffset,
    );
  }

  @override
  Widget build(BuildContext context) {
    _noteBuild();
    final playing = ref.watch(
      playerControllerProvider.select((state) => state.isPlaying),
    );
    final duration = ref.watch(
      playerControllerProvider.select((state) => state.duration),
    );
    if (_playing != playing) {
      LyricsDiagnostics.key('view.playing', {
        'playing': playing,
        'clockMs': _clock.value.inMilliseconds,
        'index': _currentIndex,
      });
    }
    _playing = playing;
    _maxDuration =
        duration ?? (widget.lines.isEmpty ? null : widget.lines.last.end);
    _clock.sync(playing: playing, max: _maxDuration);

    if (!playing) {
      // 暂停时 Ticker 不推进；帧末补一次行索引校准。
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _updateCurrentIndex(_clock.value + widget.syncOffset);
        }
      });
    }

    final interludeByAnchor = <int, LyricInterlude>{
      for (final interlude in _interludes) interlude.anchorIndex: interlude,
    };
    final leadingInterlude = interludeByAnchor[-1];

    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (notification is ScrollStartNotification &&
            notification.dragDetails != null) {
          _onScrollStarted();
        } else if (notification is ScrollEndNotification) {
          _onScrollEnded();
        }
        return false;
      },
      child: SingleChildScrollView(
        key: _viewportKey,
        controller: _scroll,
        child: _LyricsShift(
          key: _shiftKey,
          enabled: _revealAnchorTop != null,
          activeKey: _revealAnchorIndex >= 0
              ? _lineKeys[_revealAnchorIndex]
              : null,
          anchorTop: _revealAnchorTop ?? 0,
          scrollOffset: _scroll.hasClients ? _scroll.offset : 0,
          child: Padding(
            padding: const EdgeInsets.only(
              top: _topPadding,
              bottom: _bottomPadding,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (leadingInterlude != null)
                    _buildInterludeDots(leadingInterlude),
                  for (var index = 0; index < widget.lines.length; index++) ...[
                    _LyricLineLayer(
                      key: _lineKeys.putIfAbsent(index, GlobalKey.new),
                      motion: _motion,
                      animation: _lineAnimation,
                      activeLine: _activeLine,
                      blurFactor: _blurFactor,
                      boundaryWindow: _boundaryWindow,
                      index: index,
                      blurFade: _blurFade,
                      child: _ActiveLyricLine(
                        currentLine: _currentLine,
                        index: index,
                        builder: (context, active) => KaraokeLyricLine(
                          line: widget.lines[index],
                          clock: _clock,
                          isActive: active,
                          fontSize: widget.fontSize,
                          // 已唱与未唱使用同一颜色，亮度层级交给行级透明度
                          // 与行内遮罩，避免切行时发生色相跳变。
                          sungColor: widget.colors.content,
                          unsungColor: widget.colors.content,
                          translationSungColor: widget.colors.content
                              .withValues(alpha: 0.4),
                          translationUnsungColor: widget.colors.content
                              .withValues(alpha: 0.4),
                          onTap: () => widget.onSeek(widget.lines[index].start),
                          translationReveal: widget.translationReveal,
                          romanizationReveal: widget.romanizationReveal,
                          timeOffset: widget.syncOffset,
                        ),
                      ),
                    ),
                    if (interludeByAnchor[index] != null)
                      _buildInterludeDots(interludeByAnchor[index]!),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 只在自己成为/退出当前行时重建，避免行切换时重建整棵歌词列表。
class _ActiveLyricLine extends StatefulWidget {
  const _ActiveLyricLine({
    required this.currentLine,
    required this.index,
    required this.builder,
  });

  final ValueListenable<int> currentLine;
  final int index;
  final Widget Function(BuildContext context, bool active) builder;

  @override
  State<_ActiveLyricLine> createState() => _ActiveLyricLineState();
}

class _ActiveLyricLineState extends State<_ActiveLyricLine> {
  late bool _active = widget.currentLine.value == widget.index;

  @override
  void initState() {
    super.initState();
    widget.currentLine.addListener(_handle);
  }

  @override
  void didUpdateWidget(covariant _ActiveLyricLine oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.currentLine, widget.currentLine)) {
      oldWidget.currentLine.removeListener(_handle);
      widget.currentLine.addListener(_handle);
    }
    _active = widget.currentLine.value == widget.index;
  }

  void _handle() {
    final active = widget.currentLine.value == widget.index;
    if (active == _active) {
      return;
    }
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      // 当前正处于构建阶段，随后这次构建会读到新的 _active。
      _active = active;
      return;
    }
    setState(() => _active = active);
  }

  @override
  void dispose() {
    widget.currentLine.removeListener(_handle);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _active);
}

/// 单行的行级动效：透明度、缩放、模糊与滚动位移补偿。
///
/// 数值全部来自 [LyricsMotion] 的共享时间轴，子组件通过 `child` 缓存，
/// 过渡期间只有几个轻量包装层被重建。
class _LyricLineLayer extends StatefulWidget {
  const _LyricLineLayer({
    super.key,
    required this.motion,
    required this.animation,
    required this.activeLine,
    required this.blurFactor,
    required this.boundaryWindow,
    required this.index,
    required this.blurFade,
    required this.child,
  });

  final LyricsMotion motion;

  /// 由父级复用同一份合并后的 Listenable，避免每行每帧新建 merge 对象。
  final Listenable animation;

  /// 当前激活行。变化时只有跨越近/远窗口的行需要重建。
  final ValueListenable<int> activeLine;

  /// 远处行共享的量化模糊系数，避免每行单独监听连续动画。
  final ValueListenable<double> blurFactor;
  final int boundaryWindow;
  final int index;

  /// 模糊强度系数：手动翻阅时渐变到 0，停止后延迟渐变回 1。
  final Animation<double> blurFade;
  final Widget child;

  @override
  State<_LyricLineLayer> createState() => _LyricLineLayerState();
}

class _LyricLineLayerState extends State<_LyricLineLayer> {
  /// 只有当前行附近的歌词逐帧更新；远处行按距离分档静态处理。
  ///
  /// 逐帧模糊需要重新光栅化，窗口越大越容易掉帧；4 行足够覆盖视口内的
  /// 过渡。更远的行分档计算，超出边界窗口后不再施加模糊。
  static const _animateWindow = 4;

  /// 按 0.25px 量化并缓存模糊滤镜：
  /// sigma 每帧都在变，复用相同滤镜可以让图层少做一次重新光栅化。
  static final _blurFilters = <int, ui.ImageFilter>{};
  static final _layerWatch = Stopwatch();

  static ui.ImageFilter _blurFilter(double sigma) {
    final key = (sigma * 4).round().clamp(0, 400);
    return _blurFilters.putIfAbsent(
      key,
      () => ui.ImageFilter.blur(
        sigmaX: key / 4,
        sigmaY: key / 4,
        tileMode: TileMode.decal,
      ),
    );
  }

  /// 0 为逐帧动画窗口，1/2 为远行档位，3 表示已在可视范围之外。
  int _bucketFor(int active) {
    final distance = active < 0 ? widget.index : (widget.index - active).abs();
    if (distance <= _animateWindow) {
      return 0;
    }
    if (distance <= _animateWindow * 2) {
      return 1;
    }
    if (distance <= widget.boundaryWindow) {
      return 2;
    }
    return 3;
  }

  late int _bucket = _bucketFor(widget.activeLine.value);

  @override
  void initState() {
    super.initState();
    widget.activeLine.addListener(_handleActive);
  }

  @override
  void didUpdateWidget(covariant _LyricLineLayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.activeLine, widget.activeLine)) {
      oldWidget.activeLine.removeListener(_handleActive);
      widget.activeLine.addListener(_handleActive);
    }
    _bucket = _bucketFor(widget.activeLine.value);
  }

  /// 只有跨过距离档位时才重建；同一档位内的动画由 motion 自己驱动。
  void _handleActive() {
    final bucket = _bucketFor(widget.activeLine.value);
    if (bucket == _bucket) {
      return;
    }
    setState(() => _bucket = bucket);
  }

  @override
  void dispose() {
    widget.activeLine.removeListener(_handleActive);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_bucket != 0) {
      // 远行按档位取固定透明度与模糊；窗口外（bucket 3）不再模糊，
      // 这部分歌词通常已经在视口之外，模糊只会白白消耗光栅化。
      final representative = _bucket == 1
          ? _animateWindow + 1
          : widget.boundaryWindow;
      final alpha = _bucket == 3
          ? LyricsMotionSpec.minEmphasis
          : LyricsMotionSpec.emphasisAt(representative);
      final blur = _bucket == 3
          ? 0.0
          : LyricsMotionSpec.blurForDistance(representative);
      final decorated = ValueListenableBuilder<double>(
        valueListenable: widget.blurFactor,
        child: widget.child,
        builder: (context, factor, child) {
          return _decorate(
            child!,
            alpha: alpha,
            scale: LyricsMotionSpec.inactiveScale,
            offset: 0,
            blur: blur * factor,
          );
        },
      );
      return _bucket <= 2 ? RepaintBoundary(child: decorated) : decorated;
    }

    // 模糊只跟距离有关，不随过渡进度逐帧变化；否则每一帧都要重新
    // 光栅化整行的模糊图层。透明度/缩放仍然平滑过渡。
    final animated = AnimatedBuilder(
      animation: widget.animation,
      child: widget.child,
      builder: (context, child) {
        _layerWatch
          ..reset()
          ..start();
        final current = widget.activeLine.value;
        final currentDistance = current < 0
            ? widget.index
            : (widget.index - current).abs();
        final targetBlur = LyricsMotionSpec.blurForDistance(currentDistance);
        final fade = widget.blurFade.value;
        final result = _decorate(
          child!,
          alpha: widget.motion.alphaAt(widget.index),
          scale: widget.motion.scaleAt(widget.index),
          offset: widget.motion.offsetAt(widget.index),
          blur: targetBlur * fade,
        );
        _layerWatch.stop();
        if (_layerWatch.elapsedMicroseconds > 2000) {
          LyricsDiagnostics.log('layer.build', {
            'index': widget.index,
            'ms': _layerWatch.elapsedMilliseconds,
            'active': current,
          });
        }
        return result;
      },
    );
    return RepaintBoundary(child: animated);
  }

  Widget _decorate(
    Widget child, {
    required double alpha,
    required double scale,
    required double offset,
    required double blur,
  }) {
    Widget result = child;
    if (blur > 0.12) {
      // 模糊输出会溢出行的排版盒，盖到相邻行上；先裁剪到本行再叠加，
      // 否则下一行的模糊文字会不断覆在当前行上，看起来像颜色被遮盖。
      result = ClipRect(
        child: ImageFiltered(imageFilter: _blurFilter(blur), child: result),
      );
    }
    if (alpha < 0.999) {
      result = Opacity(opacity: alpha, child: result);
    }
    if ((scale - 1).abs() > 0.001) {
      // 绕左侧对齐边缩放，右侧只溢出到页面留白里。
      result = Transform.scale(
        scale: scale,
        alignment: Alignment.centerLeft,
        child: result,
      );
    }
    if (offset.abs() > 0.05) {
      result = Transform.translate(offset: Offset(0, offset), child: result);
    }
    return result;
  }
}

/// 展开/收起动画的绘制期位移补偿。
///
/// 行高连续变化时，激活行的内容坐标会移动；这里在绘制阶段把整段歌词平移
/// 相同的量，使它停在动画开始时的视口位置。滚动位置完全不变，因此不会
/// 出现“先滚动再纠正”造成的逐帧抖动；动画结束后再把位移折算回滚动位置。
class _LyricsShift extends SingleChildRenderObjectWidget {
  const _LyricsShift({
    super.key,
    required this.enabled,
    required this.activeKey,
    required this.anchorTop,
    required this.scrollOffset,
    required super.child,
  });

  final bool enabled;
  final GlobalKey? activeKey;
  final double anchorTop;
  final double scrollOffset;

  @override
  _RenderLyricsShift createRenderObject(BuildContext context) {
    return _RenderLyricsShift(
      enabled: enabled,
      activeKey: activeKey,
      anchorTop: anchorTop,
      scrollOffset: scrollOffset,
    );
  }

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderLyricsShift renderObject,
  ) {
    renderObject.configure(
      enabled: enabled,
      activeKey: activeKey,
      anchorTop: anchorTop,
      scrollOffset: scrollOffset,
    );
  }
}

class _RenderLyricsShift extends RenderProxyBox {
  _RenderLyricsShift({
    required this.enabled,
    required this.activeKey,
    required this.anchorTop,
    required this.scrollOffset,
  });

  bool enabled;
  GlobalKey? activeKey;
  double anchorTop;
  double scrollOffset;
  double _shift = 0;

  /// 当前绘制位移；动画结束后用于折算回滚动位置。
  double get shift => _shift;

  /// 折算完成时立即清零，避免位移与滚动位置在同一帧各生效一次。
  void resetShift() {
    if (_shift == 0) {
      return;
    }
    _shift = 0;
    markNeedsPaint();
  }

  void configure({
    required bool enabled,
    required GlobalKey? activeKey,
    required double anchorTop,
    required double scrollOffset,
  }) {
    var changed = false;
    if (this.enabled != enabled) {
      this.enabled = enabled;
      changed = true;
    }
    if (!identical(this.activeKey, activeKey)) {
      this.activeKey = activeKey;
      changed = true;
    }
    if (this.anchorTop != anchorTop) {
      this.anchorTop = anchorTop;
      changed = true;
    }
    if (this.scrollOffset != scrollOffset) {
      this.scrollOffset = scrollOffset;
      changed = true;
    }
    if (changed) {
      markNeedsLayout();
    }
  }

  @override
  void performLayout() {
    super.performLayout();
    _applyShift(_resolveShift());
  }

  double _resolveShift() {
    if (!enabled) {
      return 0;
    }
    final child = this.child;
    final box = activeKey?.currentContext?.findRenderObject();
    if (child == null || box is! RenderBox || !box.attached) {
      return _shift;
    }
    // 以自身子节点为界测量：既避开绘制位移造成的反馈，也不需要读取行尺寸。
    final contentTop = box.localToGlobal(Offset.zero, ancestor: child).dy;
    return anchorTop - (contentTop - scrollOffset);
  }

  void _applyShift(double value) {
    if ((_shift - value).abs() < 0.01) {
      return;
    }
    _shift = value;
    markNeedsPaint();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final child = this.child;
    if (child == null) {
      return;
    }
    if (_shift.abs() < 0.01) {
      super.paint(context, offset);
      return;
    }
    context.paintChild(child, offset + Offset(0, _shift));
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    super.applyPaintTransform(child, transform);
    if (_shift.abs() >= 0.01) {
      transform.translateByDouble(0.0, _shift, 0.0, 1.0);
    }
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    final child = this.child;
    if (child == null) {
      return false;
    }
    return child.hitTest(result, position: position - Offset(0, _shift));
  }
}

class _PlainLyricsView extends StatefulWidget {
  const _PlainLyricsView({
    required this.lines,
    required this.fontSize,
    required this.colors,
    required this.translationReveal,
    required this.romanizationReveal,
  });

  final List<LyricLine> lines;
  final double fontSize;
  final _LyricsColors colors;
  final Animation<double> translationReveal;
  final Animation<double> romanizationReveal;

  @override
  State<_PlainLyricsView> createState() => _PlainLyricsViewState();
}

class _PlainLyricsViewState extends State<_PlainLyricsView> {
  final _scroll = ScrollController();
  final _viewportKey = GlobalKey();
  final _shiftKey = GlobalKey();
  final _lineKeys = <int, GlobalKey>{};

  double? _anchorTop;
  int _anchorIndex = -1;
  var _finishScheduled = false;

  @override
  void initState() {
    super.initState();
    widget.translationReveal.addListener(_handleRevealTick);
    widget.romanizationReveal.addListener(_handleRevealTick);
  }

  @override
  void didUpdateWidget(covariant _PlainLyricsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.lines, widget.lines)) {
      _lineKeys.clear();
      _anchorTop = null;
      _anchorIndex = -1;
    }
  }

  @override
  void dispose() {
    widget.translationReveal.removeListener(_handleRevealTick);
    widget.romanizationReveal.removeListener(_handleRevealTick);
    _scroll.dispose();
    super.dispose();
  }

  /// 静态歌词没有焦点行，用视口内最靠上的一行做锚点，避免展开/收起时
  /// 正在阅读的内容整体被顶走。
  void _handleRevealTick() {
    if (_anchorTop != null) {
      if (!widget.translationReveal.isAnimating &&
          !widget.romanizationReveal.isAnimating) {
        _scheduleFinish();
      }
      return;
    }
    if (!_scroll.hasClients) {
      return;
    }
    final anchor = _topVisibleLine();
    if (anchor == null) {
      return;
    }
    setState(() {
      _anchorTop = anchor.top;
      _anchorIndex = anchor.index;
    });
  }

  ({int index, double top})? _topVisibleLine() {
    final viewport = _viewportKey.currentContext?.findRenderObject();
    if (viewport is! RenderBox) {
      return null;
    }
    for (var index = 0; index < widget.lines.length; index++) {
      final box = _lineKeys[index]?.currentContext?.findRenderObject();
      if (box is! RenderBox) {
        continue;
      }
      final top = box.localToGlobal(Offset.zero, ancestor: viewport).dy;
      if (top + box.size.height > 0) {
        return (index: index, top: top);
      }
    }
    return null;
  }

  void _scheduleFinish() {
    if (_finishScheduled) {
      return;
    }
    _finishScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _finishScheduled = false;
      _finish();
    });
  }

  void _finish() {
    if (!mounted || _anchorTop == null) {
      return;
    }
    final renderObject = _shiftKey.currentContext?.findRenderObject();
    final shift = renderObject is _RenderLyricsShift ? renderObject.shift : 0.0;
    if (_scroll.hasClients && shift.abs() > 0.5) {
      final target = (_scroll.offset - shift).clamp(
        0.0,
        _scroll.position.maxScrollExtent,
      );
      if ((target - _scroll.offset).abs() > 0.5) {
        _scroll.jumpTo(target);
      }
    }
    if (renderObject is _RenderLyricsShift) {
      renderObject.resetShift();
    }
    setState(() {
      _anchorTop = null;
      _anchorIndex = -1;
    });
  }

  @override
  Widget build(BuildContext context) {
    final lines = widget.lines;
    final fontSize = widget.fontSize;
    final colors = widget.colors;

    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        // 拖动优先：先把当前的绘制期补偿折算回滚动位置。
        if (notification is ScrollStartNotification &&
            notification.dragDetails != null &&
            _anchorTop != null) {
          _finish();
        }
        return false;
      },
      child: SingleChildScrollView(
        key: _viewportKey,
        controller: _scroll,
        child: _LyricsShift(
          key: _shiftKey,
          enabled: _anchorTop != null,
          activeKey: _anchorIndex >= 0 ? _lineKeys[_anchorIndex] : null,
          anchorTop: _anchorTop ?? 0,
          scrollOffset: _scroll.hasClients ? _scroll.offset : 0,
          // 底部留白要避开固定的渐隐遮罩，否则最后几行会被盖住。
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 130, 24, 110),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var index = 0; index < lines.length; index++)
                  Padding(
                    key: _lineKeys.putIfAbsent(index, GlobalKey.new),
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          lines[index].text,
                          style: TextStyle(
                            color: lines[index].kind == LyricLineKind.credit
                                ? colors.content.withValues(alpha: 0.5)
                                : colors.content.withValues(alpha: 0.85),
                            fontSize: fontSize,
                            height: 1.4,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        if (lines[index].translation != null)
                          LyricExtrasReveal(
                            reveal: widget.translationReveal,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const SizedBox(height: 4),
                                Text(
                                  lines[index].translation!,
                                  style: TextStyle(
                                    color: colors.content.withValues(
                                      alpha: 0.45,
                                    ),
                                    fontSize: fontSize * 0.72,
                                    height: 1.3,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        if (lines[index].romanization != null)
                          LyricExtrasReveal(
                            reveal: widget.romanizationReveal,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const SizedBox(height: 2),
                                Text(
                                  lines[index].romanization!,
                                  style: TextStyle(
                                    color: colors.content.withValues(
                                      alpha: 0.4,
                                    ),
                                    fontSize: fontSize * 0.62,
                                    height: 1.25,
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TopFade extends StatelessWidget {
  const _TopFade({required this.colors});

  final _LyricsColors colors;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topCenter,
      child: SizedBox(
        width: double.infinity,
        height: 130,
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [colors.container, colors.container.withValues(alpha: 0)],
            ),
          ),
        ),
      ),
    );
  }
}

class _BottomFade extends StatelessWidget {
  const _BottomFade({required this.colors});

  final _LyricsColors colors;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.bottomCenter,
      child: SizedBox(
        width: double.infinity,
        height: 96,
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [colors.container.withValues(alpha: 0), colors.container],
            ),
          ),
        ),
      ),
    );
  }
}

/// 底部控制区：播放按钮 + 进度条 + 工具栏。
class _LyricsControls extends ConsumerStatefulWidget {
  const _LyricsControls({
    required this.colors,
    required this.synced,
    required this.syncControlsVisible,
    required this.onSyncedChanged,
    required this.onMore,
    this.showModeLabels = true,
  });

  final _LyricsColors colors;
  final bool synced;
  final bool syncControlsVisible;
  final bool showModeLabels;
  final ValueChanged<bool> onSyncedChanged;
  final VoidCallback onMore;

  @override
  ConsumerState<_LyricsControls> createState() => _LyricsControlsState();
}

class _LyricsControlsState extends ConsumerState<_LyricsControls> {
  static const _seekTolerance = Duration(milliseconds: 900);

  /// 位置是高频广播，只有进度条与拖动回填逻辑消费。
  late final ValueNotifier<Duration> _position;
  Duration _totalDuration = Duration.zero;
  double? _dragFraction;
  double? _pendingFraction;
  Timer? _pendingTimer;

  @override
  void initState() {
    super.initState();
    _position = ref.read(playerPositionProvider);
    _position.addListener(_handlePositionForPending);
  }

  /// 实际位置追上用户目标后，再把控制权交还给真实进度。
  void _handlePositionForPending() {
    final pending = _pendingFraction;
    if (pending == null || _dragFraction != null) {
      return;
    }
    final targetMs = (_totalDuration.inMilliseconds * pending).round();
    if ((_position.value.inMilliseconds - targetMs).abs() <=
        _seekTolerance.inMilliseconds) {
      _pendingTimer?.cancel();
      _pendingTimer = null;
      setState(() => _pendingFraction = null);
    }
  }

  @override
  void dispose() {
    _position.removeListener(_handlePositionForPending);
    _pendingTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    final playing = ref.watch(
      playerControllerProvider.select((state) => state.isPlaying),
    );
    final duration = ref.watch(
      playerControllerProvider.select((state) => state.duration),
    );
    final track = ref.watch(
      playerControllerProvider.select((state) => state.track),
    );
    final syncOffset = ref.watch(
      lyricsDisplaySettingsProvider.select((settings) => settings.syncOffset),
    );

    final totalDuration = duration != null && duration > Duration.zero
        ? duration
        : (track?.duration ?? Duration.zero);
    _totalDuration = totalDuration;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 260),
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            transitionBuilder: (child, animation) => SizeTransition(
              sizeFactor: animation,
              alignment: Alignment.topCenter,
              child: FadeTransition(opacity: animation, child: child),
            ),
            child: !widget.syncControlsVisible
                ? const SizedBox(
                    key: ValueKey('sync-controls-hidden'),
                    width: double.infinity,
                  )
                : Padding(
                    key: const ValueKey('sync-controls'),
                    padding: const EdgeInsets.only(bottom: 8),
                    child: _LyricsSyncControls(
                      colors: colors,
                      offset: syncOffset,
                      onChanged: ref
                          .read(lyricsDisplaySettingsProvider.notifier)
                          .setSyncOffset,
                    ),
                  ),
          ),
          Row(
            children: [
              _PlayPauseButton(
                playing: playing,
                colors: colors,
                onTap: () =>
                    ref.read(playerControllerProvider.notifier).togglePlay(),
              ),
              const SizedBox(width: 12),
              Expanded(
                // 波浪进度条放在白色药丸背景上，与底部按钮保持同一层级。
                child: Container(
                  height: 50,
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  decoration: BoxDecoration(
                    color: colors.controlContainer,
                    borderRadius: BorderRadius.circular(50),
                  ),
                  child: Center(
                    child: ValueListenableBuilder<Duration>(
                      valueListenable: _position,
                      builder: (context, position, _) {
                        final progress = totalDuration.inMilliseconds > 0
                            ? (position.inMilliseconds /
                                      totalDuration.inMilliseconds)
                                  .clamp(0.0, 1.0)
                                  .toDouble()
                            : 0.0;
                        final value =
                            _dragFraction ?? _pendingFraction ?? progress;
                        return WaveProgressSlider(
                          value: value,
                          playing: playing,
                          activeColor: colors.accent,
                          inactiveColor: colors.controlContent.withValues(
                            alpha: 0.16,
                          ),
                          thumbColor: colors.accent,
                          onChanged: (next) {
                            _pendingTimer?.cancel();
                            _pendingTimer = null;
                            setState(() {
                              _dragFraction = next;
                              _pendingFraction = null;
                            });
                          },
                          onChangeEnd: (next) {
                            _pendingTimer?.cancel();
                            setState(() {
                              _dragFraction = null;
                              _pendingFraction = next;
                            });
                            _pendingTimer = Timer(
                              const Duration(seconds: 2),
                              () {
                                if (!mounted || _pendingFraction != next) {
                                  return;
                                }
                                setState(() => _pendingFraction = null);
                              },
                            );
                            ref
                                .read(playerControllerProvider.notifier)
                                .seek(totalDuration * next);
                          },
                        );
                      },
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              CircleIconButton(
                size: 48,
                iconSize: 24,
                icon: Icons.arrow_back_rounded,
                tooltip: '返回',
                onPressed: () => Navigator.of(context).maybePop(),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Row(
                  children: [
                    Expanded(
                      child: _ModeSegment(
                        label: widget.showModeLabels ? '逐行' : '',
                        active: widget.synced,
                        enabled: true,
                        colors: colors,
                        onTap: () => widget.onSyncedChanged(true),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _ModeSegment(
                        label: widget.showModeLabels ? '静态' : '',
                        active: !widget.synced,
                        enabled: true,
                        colors: colors,
                        onTap: () => widget.onSyncedChanged(false),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              CircleIconButton(
                size: 48,
                iconSize: 24,
                icon: Icons.more_vert_rounded,
                tooltip: '更多',
                onPressed: widget.onMore,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 歌词同步控制：与 PixelPlayer 的 `LyricsSyncControls` 一致的胶囊按钮组。
///
/// 细调步进 0.1s、快速步进 0.5s；中间显示当前偏移，点按可复位。
/// 偏移范围前后各 10 秒，到达边界后对应按钮禁用。
class _LyricsSyncControls extends StatelessWidget {
  const _LyricsSyncControls({
    required this.colors,
    required this.offset,
    required this.onChanged,
  });

  final _LyricsColors colors;
  final Duration offset;
  final ValueChanged<Duration> onChanged;

  static const _maxMs = 10000;
  static const _fineStepMs = 100;
  static const _coarseStepMs = 500;

  static String _format(int milliseconds) {
    if (milliseconds == 0) {
      return '0s';
    }
    final seconds = (milliseconds / 1000).toStringAsFixed(1);
    return '${milliseconds > 0 ? '+' : ''}${seconds}s';
  }

  @override
  Widget build(BuildContext context) {
    final milliseconds = offset.inMilliseconds.clamp(-_maxMs, _maxMs);
    final canDecrease = milliseconds > -_maxMs;
    final canIncrease = milliseconds < _maxMs;

    void adjust(int delta) {
      onChanged(
        Duration(milliseconds: (milliseconds + delta).clamp(-_maxMs, _maxMs)),
      );
    }

    return Container(
      height: 52,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: colors.controlContainer,
        borderRadius: BorderRadius.circular(50),
      ),
      child: Row(
        children: [
          _SyncStepButton(
            colors: colors,
            label: '−0.5',
            onTap: canDecrease ? () => adjust(-_coarseStepMs) : null,
          ),
          const SizedBox(width: 6),
          _SyncStepButton(
            colors: colors,
            label: '−0.1',
            onTap: canDecrease ? () => adjust(-_fineStepMs) : null,
          ),
          const SizedBox(width: 6),
          _SyncStepButton(
            colors: colors,
            label: _format(milliseconds),
            flex: 13,
            filled: milliseconds != 0,
            fontSize: 12,
            onTap: milliseconds == 0 ? null : () => onChanged(Duration.zero),
          ),
          const SizedBox(width: 6),
          _SyncStepButton(
            colors: colors,
            label: '+0.1',
            onTap: canIncrease ? () => adjust(_fineStepMs) : null,
          ),
          const SizedBox(width: 6),
          _SyncStepButton(
            colors: colors,
            label: '+0.5',
            onTap: canIncrease ? () => adjust(_coarseStepMs) : null,
          ),
        ],
      ),
    );
  }
}

/// 单个胶囊按钮：默认使用 secondaryFixedDim 填充，对齐 PixelPlayer 的
/// M3 Expressive 按钮配色；居中复位按钮在偏移为零时改为无底色文本。
class _SyncStepButton extends StatelessWidget {
  const _SyncStepButton({
    required this.colors,
    required this.label,
    required this.onTap,
    this.flex = 10,
    this.filled = true,
    this.fontSize = 11,
  });

  final _LyricsColors colors;
  final String label;
  final VoidCallback? onTap;
  final int flex;
  final bool filled;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final enabled = onTap != null;
    final background = filled
        ? (enabled
              ? colors.syncButtonContainer
              : colors.syncButtonContainer.withValues(alpha: 0.4))
        : Colors.transparent;
    final foreground = filled
        ? (enabled
              ? colors.syncButtonContent
              : colors.syncButtonContent.withValues(alpha: 0.38))
        : colors.controlContent;

    return Expanded(
      flex: flex,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        height: 44,
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(50),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onTap == null
                ? null
                : () {
                    AppHaptics.selectionClick();
                    onTap!();
                  },
            customBorder: const StadiumBorder(),
            child: Center(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(
                  fontSize: fontSize,
                  fontWeight: FontWeight.w700,
                  color: foreground,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 播放/暂停按钮：播放中为圆角方形，暂停时为圆形。
class _PlayPauseButton extends StatelessWidget {
  const _PlayPauseButton({
    required this.playing,
    required this.colors,
    required this.onTap,
  });

  final bool playing;
  final _LyricsColors colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final radius = playing ? 18.0 : 50.0;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
      width: 78,
      height: 78,
      decoration: BoxDecoration(
        color: colors.playPauseContainer,
        borderRadius: BorderRadius.circular(radius),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: () {
            AppHaptics.selectionClick();
            onTap();
          },
          customBorder: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radius),
          ),
          child: Center(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 180),
              transitionBuilder: (child, animation) =>
                  FadeTransition(opacity: animation, child: child),
              child: Icon(
                playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                key: ValueKey(playing),
                size: 32,
                color: colors.playPauseContent,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ModeSegment extends StatelessWidget {
  const _ModeSegment({
    required this.label,
    required this.active,
    required this.enabled,
    required this.colors,
    required this.onTap,
  });

  final String label;
  final bool active;
  final bool enabled;
  final _LyricsColors colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final foreground = active
        ? colors.accentContent
        : colors.controlContent.withValues(alpha: enabled ? 1 : 0.35);

    return AnimatedContainer(
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
      height: 50,
      decoration: BoxDecoration(
        color: active ? colors.accent : colors.controlContainer,
        borderRadius: BorderRadius.circular(50),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: enabled ? onTap : null,
          customBorder: const StadiumBorder(),
          child: Center(
            child: Text(
              label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelLarge?.copyWith(
                color: foreground,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
