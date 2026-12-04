import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/platform/desktop_lyric_channel.dart';
import '../settings/settings_controller.dart';
import 'data/lyrics_models.dart';
import 'lyrics_controller.dart';
import 'player_controller.dart';

/// 桌面歌词的全局控制器。
///
/// 不渲染任何界面，只把当前活跃歌词行推送到 Android 原生悬浮窗：
/// - 设置开关 → 显示 / 隐藏浮窗；
/// - 播放位置或歌词变化 → 更新歌词与译文；
/// - 回到前台 → 重试显示（用户可能刚在系统设置里授予悬浮窗权限）。
class DesktopLyricsController extends ConsumerStatefulWidget {
  const DesktopLyricsController({super.key});

  @override
  ConsumerState<DesktopLyricsController> createState() =>
      _DesktopLyricsControllerState();
}

class _DesktopLyricsControllerState
    extends ConsumerState<DesktopLyricsController>
    with WidgetsBindingObserver {
  /// 原生浮窗是否已请求显示；仅在需要重新尝试显示时复位。
  var _visible = false;

  /// 上一次推送的内容，避免播放进度每次刷新都跨平台通信。
  String? _lastText;
  String? _lastTranslation;

  /// 播放位置是独立高频广播，只在内容变化时才跨平台推送。
  late final ValueNotifier<Duration> _position;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _position = ref.read(playerPositionProvider);
    _position.addListener(_pushLyric);
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncOverlay());
  }

  @override
  void dispose() {
    _position.removeListener(_pushLyric);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      return;
    }
    // 从系统授权页回来时，之前的 show 可能因缺少权限而失败，这里重试。
    _visible = false;
    _syncOverlay();
  }

  @override
  Widget build(BuildContext context) {
    // 播放位置、歌曲或播放状态变化时同步浮窗内容。
    ref.listen(playerControllerProvider, (previous, next) => _syncOverlay());

    // 歌词加载完成或切歌后重新拉取时刷新。
    ref.listen(currentLyricsProvider, (previous, next) => _pushLyric());

    ref.listen(
      settingsControllerProvider.select(
        (settings) => settings.desktopLyricsEnabled,
      ),
      (previous, next) {
        if (previous == next) {
          return;
        }
        if (next) {
          // 重新开启时强制再显示一次，覆盖此前 show 因缺少权限失败的情况。
          _visible = false;
        }
        // 关闭时保留 _visible，让 _syncOverlay 能真正执行隐藏；否则浮窗会残留。
        _syncOverlay();
      },
    );

    ref.listen(
      settingsControllerProvider.select(
        (settings) => settings.desktopLyricsTranslation,
      ),
      (previous, next) {
        if (previous == next) {
          return;
        }
        // 译文开关变化时绕过内容去重，立即刷新。
        _lastText = null;
        _pushLyric();
      },
    );

    ref.listen(
      settingsControllerProvider.select(
        (settings) => settings.desktopLyricsDraggable,
      ),
      (previous, next) {
        if (previous == next) {
          return;
        }
        unawaited(DesktopLyricChannel.instance.setDraggable(next));
      },
    );

    return const SizedBox.shrink();
  }

  /// 根据设置与当前歌曲决定显示或隐藏浮窗，并刷新歌词。
  void _syncOverlay() {
    final settings = ref.read(settingsControllerProvider);
    final hasTrack = ref.read(playerControllerProvider).track != null;
    final shouldShow = settings.desktopLyricsEnabled && hasTrack;

    if (!shouldShow) {
      if (_visible) {
        _visible = false;
        _lastText = null;
        _lastTranslation = null;
        unawaited(DesktopLyricChannel.instance.hide());
      }
      return;
    }

    if (!_visible) {
      _visible = true;
      unawaited(DesktopLyricChannel.instance.show());
      unawaited(
        DesktopLyricChannel.instance.setDraggable(
          settings.desktopLyricsDraggable,
        ),
      );
    }
    _pushLyric();
  }

  /// 把当前活跃歌词行推送到原生浮窗；没有歌词时显示歌曲名。
  void _pushLyric() {
    if (!mounted) {
      return;
    }
    final settings = ref.read(settingsControllerProvider);
    if (!settings.desktopLyricsEnabled) {
      return;
    }

    final player = ref.read(playerControllerProvider);
    final track = player.track;
    final platform = player.platform;
    if (track == null) {
      return;
    }

    final lyrics = ref.read(currentLyricsProvider).asData?.value;
    // 切歌瞬间歌词可能仍是上一首的结果，来源不匹配时按无歌词处理。
    // 没有来源信息的歌词无法校验，直接采用。
    final matched =
        lyrics != null &&
        platform != null &&
        (lyrics.source == null ||
            (lyrics.source!.songId == track.id &&
                lyrics.source!.platform == platform.serverKey));
    final line = matched
        ? _findActiveLine(lyrics, _position.value + settings.lyricsSyncOffset)
        : null;

    final text = line?.text ?? _fallbackText(track.title, track.artist);
    final translation = settings.desktopLyricsTranslation
        ? (line?.translation ?? '')
        : '';

    if (text == _lastText && translation == _lastTranslation) {
      return;
    }
    _lastText = text;
    _lastTranslation = translation;
    unawaited(
      DesktopLyricChannel.instance.updateLyric(text, translation: translation),
    );
  }

  /// 与歌词页一致：取开始时间不晚于当前进度的最后一行。
  LyricLine? _findActiveLine(Lyrics lyrics, Duration position) {
    final pos = position.inMilliseconds;
    var low = 0;
    var high = lyrics.lines.length - 1;
    LyricLine? active;
    while (low <= high) {
      final middle = (low + high) ~/ 2;
      if (lyrics.lines[middle].start.inMilliseconds <= pos) {
        active = lyrics.lines[middle];
        low = middle + 1;
      } else {
        high = middle - 1;
      }
    }
    return active;
  }

  String _fallbackText(String title, String artist) {
    return artist.isEmpty ? title : '$title - $artist';
  }
}
