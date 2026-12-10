import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

import '../../../core/diagnostics/lyrics_diagnostics.dart';

/// 帧级播放时钟。
///
/// 位置流约 5Hz，逐字歌词直接用它会得到台阶式进度。这里不做插值，也不做
/// 偏差猜测：由 [sampler] 在每一帧读取播放器的实时位置，与
/// applemusic-like-lyrics 要求的「逐帧推送 currentTime」保持一致。
class LyricsClock extends ValueNotifier<Duration> {
  LyricsClock({
    required TickerProvider vsync,
    required this.sampler,
    Duration initial = Duration.zero,
  }) : super(initial) {
    _ticker = vsync.createTicker(_onTick);
  }

  /// 每帧读取播放器实时位置的采样器。
  final Duration Function() sampler;

  late final Ticker _ticker;
  Duration? _max;
  var _playing = false;
  var _disposed = false;
  var _hasTick = false;
  Duration _lastTickElapsed = Duration.zero;

  /// 同步播放状态与歌词末尾；播放时 Ticker 每帧读取 [sampler]。
  void sync({required bool playing, Duration? max}) {
    if (_disposed) {
      return;
    }
    _max = max;

    if (!playing) {
      final wasPlaying = _playing;
      final before = value;
      _playing = false;
      _hasTick = false;
      if (_ticker.isActive) {
        _ticker.stop();
      }
      _setValue(sampler());
      if (wasPlaying) {
        LyricsDiagnostics.key('clock.pause', {
          'fromMs': before.inMilliseconds,
          'toMs': value.inMilliseconds,
        });
      }
      return;
    }

    _playing = true;
    if (!_ticker.isActive) {
      _hasTick = false;
      _ticker.start();
      LyricsDiagnostics.key('clock.start', {
        'valueMs': value.inMilliseconds,
        'maxMs': _max?.inMilliseconds,
      });
    }
  }

  void _onTick(Duration elapsed) {
    if (_disposed || !_playing) {
      return;
    }
    final previous = value;
    final frameGap = _hasTick ? elapsed - _lastTickElapsed : Duration.zero;
    _lastTickElapsed = elapsed;
    _hasTick = true;

    var next = sampler();
    final max = _max;
    if (max != null && next > max) {
      next = max;
      _playing = false;
      _ticker.stop();
    }

    final positionDelta = next - previous;
    final drift = positionDelta - frameGap;
    if (positionDelta.abs() > const Duration(milliseconds: 300)) {
      LyricsDiagnostics.key('clock.seek', {
        'fromMs': previous.inMilliseconds,
        'toMs': next.inMilliseconds,
        'deltaMs': positionDelta.inMilliseconds,
      });
    } else if (drift.abs() > const Duration(milliseconds: 40)) {
      LyricsDiagnostics.key('clock.drift', {
        'fromMs': previous.inMilliseconds,
        'toMs': next.inMilliseconds,
        'frameMs': frameGap.inMilliseconds,
        'driftMs': drift.inMilliseconds,
      });
    }
    if (frameGap > const Duration(milliseconds: 40)) {
      LyricsDiagnostics.log('frame.gap', {
        'gapMs': frameGap.inMilliseconds,
        'posDeltaMs': positionDelta.inMilliseconds,
        'driftMs': drift.inMilliseconds,
      });
    } else if (LyricsDiagnostics.throttle('clock.tick')) {
      LyricsDiagnostics.log('clock.tick', {'posMs': next.inMilliseconds});
    }
    _setValue(next);
  }

  void _setValue(Duration next) {
    final safe = next < Duration.zero ? Duration.zero : next;
    if (safe == value) {
      return;
    }
    value = safe;
  }

  @override
  void dispose() {
    _disposed = true;
    _ticker.dispose();
    super.dispose();
  }
}
