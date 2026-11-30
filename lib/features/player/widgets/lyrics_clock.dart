import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

/// 帧级播放时钟。
///
/// 播放器位置流大约每 200ms 才更新一次，直接用它会得到台阶式的逐字进度。
/// 这里以最近一次采样为锚点、用 [Stopwatch] 在帧间插值；只有明显跳变
/// （seek/切歌）才重新锚定，从而得到平滑且不漂移的时间轴。
class LyricsClock extends ValueNotifier<Duration> {
  LyricsClock({required TickerProvider vsync, Duration initial = Duration.zero})
    : super(initial) {
    _ticker = vsync.createTicker(_onTick);
  }

  late final Ticker _ticker;
  final _stopwatch = Stopwatch();

  Duration _anchor = Duration.zero;
  Duration? _max;
  var _playing = false;
  var _disposed = false;

  /// 超过该偏差视为跳转，需要重新锚定。
  static const _seekThreshold = Duration(milliseconds: 180);

  /// 用播放器的最新采样校准时钟。
  void sync(Duration position, {required bool playing, Duration? max}) {
    if (_disposed) {
      return;
    }
    _max = max;

    if (!playing) {
      _playing = false;
      _stopwatch.stop();
      if (_ticker.isActive) {
        _ticker.stop();
      }
      _anchor = position;
      _setValue(position);
      return;
    }

    final predicted = _predict();
    final drift = (position - predicted).inMilliseconds.abs();
    if (!_playing || drift > _seekThreshold.inMilliseconds) {
      _anchor = position;
      _stopwatch
        ..reset()
        ..start();
    }

    _playing = true;
    if (!_ticker.isActive) {
      _ticker.start();
    }
  }

  Duration _predict() {
    if (!_playing) {
      return _anchor;
    }
    return _anchor + _stopwatch.elapsed;
  }

  void _onTick(Duration _) {
    if (_disposed || !_playing) {
      return;
    }
    var next = _predict();
    final max = _max;
    if (max != null && next > max) {
      next = max;
      _playing = false;
      _stopwatch.stop();
      _ticker.stop();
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
    _stopwatch.stop();
    super.dispose();
  }
}
