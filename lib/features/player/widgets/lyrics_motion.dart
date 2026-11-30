import 'dart:math' as math;

import 'package:flutter/animation.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

/// 歌词行切换的动效参数，数值对齐 SPICaMusic 的 `LyricUIConstants`。
abstract final class LyricsMotionSpec {
  /// 距当前行每远一行，强调度下降的比例。
  static const emphasisFactor = 0.18;

  /// 强调度下限，决定远处行最暗的程度。
  static const minEmphasis = 0.35;

  /// 当前行的放大比例。
  static const activeScale = 1.08;

  /// 远处行的最大模糊半径（逻辑像素）。
  static const maxBlurSigma = 3.5;

  /// 高亮与缩放略晚于位移开始。
  static const activeScaleDelayMs = 150;
  static const activeScaleDurationMs = 500;
  static const inactiveScaleDelayMs = 50;
  static const inactiveScaleDurationMs = 350;
  static const activeAlphaDelayMs = 250;
  static const activeAlphaDurationMs = 250;
  static const inactiveAlphaDelayMs = 250;
  static const inactiveAlphaDurationMs = 350;

  /// 位移时长随相邻行间隔在区间内线性变化。
  static const lineMoveMinDurationMs = 480;
  static const lineMoveMaxDurationMs = 750;
  static const lineGapMinMs = 200;
  static const lineGapMaxMs = 750;

  /// 当前行下方各行按距离递增延迟，最多错开四行。
  static const lineStaggerUnitMs = 25.0;
  static const lineStaggerMaxDistance = 4;

  /// 位移曲线：先缓后快再减速。
  static const moveCurve = Cubic(0.4, 0.1, 0, 1);

  /// 透明度曲线。
  static const alphaCurve = Cubic(0.39, 0.575, 0.565, 1);

  /// 按距离计算强调度，越远越淡。
  static double emphasisAt(int distance) {
    final value = 1 - distance * emphasisFactor;
    if (value < minEmphasis) {
      return minEmphasis;
    }
    return value > 1 ? 1.0 : value;
  }

  /// 由强调度换算模糊半径。
  static double blurFor(double emphasis) {
    final value = (1 - emphasis) * maxBlurSigma;
    return value <= 0 ? 0 : value;
  }

  /// 按相邻行的间隔计算本次位移时长。
  static int moveDurationForGap(int gapMs) {
    final gap = gapMs.clamp(lineGapMinMs, lineGapMaxMs);
    final fraction =
        (gap - lineGapMinMs) / (lineGapMaxMs - lineGapMinMs).toDouble();
    return (lineMoveMinDurationMs +
            (lineMoveMaxDurationMs - lineMoveMinDurationMs) * fraction)
        .round();
  }

  /// 当前行下方第 [distanceBelow] 行的错峰延迟。
  static int staggerDelayMs(int distanceBelow) {
    final n = distanceBelow.clamp(0, lineStaggerMaxDistance);
    if (n == 0) {
      return 0;
    }
    // 25ms 为单位累加：25, 44, 56, 63。
    return (lineStaggerUnitMs * 0.25 * (5 * n - n * (n + 1) / 2)).round();
  }
}

/// 单条属性的补间：延迟 + 时长 + 曲线。
class _Tween {
  const _Tween({
    required this.from,
    required this.to,
    required this.delay,
    required this.duration,
    required this.curve,
  });

  final double from;
  final double to;
  final int delay;
  final int duration;
  final Curve curve;

  int get endMs => delay + duration;

  double at(int elapsedMs) {
    if (elapsedMs <= delay) {
      return from;
    }
    if (duration <= 0) {
      return to;
    }
    final t = ((elapsedMs - delay) / duration).clamp(0.0, 1.0);
    if (t >= 1) {
      return to;
    }
    return from + (to - from) * curve.transform(t);
  }
}

class _LineMotion {
  const _LineMotion({
    required this.alpha,
    required this.scale,
    required this.offset,
  });

  final _Tween alpha;
  final _Tween scale;
  final _Tween offset;

  int get endMs => math.max(alpha.endMs, math.max(scale.endMs, offset.endMs));
}

/// 歌词行的动效时间轴。
///
/// 行切换时一次性锚定所有行的起止值，之后每帧按延迟与曲线求值，
/// 因此行组件只需在绘制/布局阶段读取数值，不必为每行维护动画控制器。
class LyricsMotion extends ChangeNotifier {
  LyricsMotion({required TickerProvider vsync}) {
    _ticker = vsync.createTicker(_onTick);
  }

  late final Ticker _ticker;

  List<_LineMotion> _lines = const [];
  int _activeIndex = -1;
  int _elapsedMs = 0;
  int _endMs = 0;
  bool _disposed = false;

  /// 当前高亮行，-1 表示尚未定位。
  int get activeIndex => _activeIndex;

  /// 是否正在过渡。
  bool get isAnimating => _ticker.isActive;

  /// 当前行的透明度。
  double alphaAt(int index) =>
      _valueAt(index, (line) => line.alpha.at(_elapsedMs));

  /// 当前行的缩放比例。
  double scaleAt(int index) =>
      _valueAt(index, (line) => line.scale.at(_elapsedMs));

  /// 当前行的纵向补偿位移（滚动跳转后的残余量）。
  double offsetAt(int index) =>
      _valueAt(index, (line) => line.offset.at(_elapsedMs));

  /// 当前行的模糊半径，由透明度推导。
  double blurAt(int index) => LyricsMotionSpec.blurFor(alphaAt(index));

  /// 直接落位到静止状态，用于首次定位、换歌与大幅跳转。
  void settle(int lineCount, {int activeIndex = -1}) {
    _activeIndex = activeIndex;
    _lines = List.generate(lineCount, (index) {
      // 尚未定位时把首行当作参照，保证远处行依然是渐暗的。
      final distance = index == activeIndex
          ? 0
          : (activeIndex < 0 ? index : (index - activeIndex).abs());
      return _LineMotion(
        alpha: _settled(LyricsMotionSpec.emphasisAt(distance)),
        scale: _settled(
          index == activeIndex ? LyricsMotionSpec.activeScale : 1,
        ),
        offset: _settled(0),
      );
    });
    _stop();
    notifyListeners();
  }

  /// 开始一次行切换。
  ///
  /// [scrollDelta] 是本次滚动跳转的位移，各行先抵消它再回落到 0，
  /// 于是列表可以立即跳到目标位置，而视觉上仍平滑移动。
  void begin({
    required int lineCount,
    required int activeIndex,
    required double scrollDelta,
    required int moveDurationMs,
  }) {
    if (lineCount <= 0) {
      settle(0);
      return;
    }

    final now = _elapsedMs;
    final lines = <_LineMotion>[];
    var end = 0;

    for (var index = 0; index < lineCount; index++) {
      final previous = index < _lines.length ? _lines[index] : null;
      final distance = (index - activeIndex).abs();
      final becomingActive = index == activeIndex;

      final alpha = LyricsMotionSpec.emphasisAt(distance);
      final scale = becomingActive ? LyricsMotionSpec.activeScale : 1.0;

      final offset = _Tween(
        from: (previous?.offset.at(now) ?? 0) + scrollDelta,
        to: 0,
        delay: index > activeIndex
            ? LyricsMotionSpec.staggerDelayMs(index - activeIndex)
            : 0,
        duration: moveDurationMs,
        curve: LyricsMotionSpec.moveCurve,
      );

      final line = _LineMotion(
        alpha: _Tween(
          from: previous?.alpha.at(now) ?? alpha,
          to: alpha,
          delay: becomingActive
              ? LyricsMotionSpec.activeAlphaDelayMs
              : LyricsMotionSpec.inactiveAlphaDelayMs,
          duration: becomingActive
              ? LyricsMotionSpec.activeAlphaDurationMs
              : LyricsMotionSpec.inactiveAlphaDurationMs,
          curve: LyricsMotionSpec.alphaCurve,
        ),
        scale: _Tween(
          from: previous?.scale.at(now) ?? scale,
          to: scale,
          delay: becomingActive
              ? LyricsMotionSpec.activeScaleDelayMs
              : LyricsMotionSpec.inactiveScaleDelayMs,
          duration: becomingActive
              ? LyricsMotionSpec.activeScaleDurationMs
              : LyricsMotionSpec.inactiveScaleDurationMs,
          curve: LyricsMotionSpec.moveCurve,
        ),
        offset: offset,
      );

      lines.add(line);
      end = math.max(end, line.endMs);
    }

    _lines = lines;
    _activeIndex = activeIndex;
    _elapsedMs = 0;
    _endMs = end;
    // 重新计时，保证每段过渡都从 0 开始；中断时以当前值为新起点。
    if (_ticker.isActive) {
      _ticker.stop();
    }
    _ticker.start();
    notifyListeners();
  }

  double _valueAt(int index, double Function(_LineMotion line) read) {
    if (index < 0 || index >= _lines.length) {
      return 1;
    }
    return read(_lines[index]);
  }

  static _Tween _settled(double value) {
    return _Tween(
      from: value,
      to: value,
      delay: 0,
      duration: 0,
      curve: LyricsMotionSpec.alphaCurve,
    );
  }

  void _stop() {
    if (_ticker.isActive) {
      _ticker.stop();
    }
    _elapsedMs = 0;
    _endMs = 0;
  }

  void _onTick(Duration elapsed) {
    if (_disposed || !_ticker.isActive) {
      return;
    }
    _elapsedMs = elapsed.inMilliseconds;
    if (_elapsedMs >= _endMs) {
      _elapsedMs = _endMs;
      _ticker.stop();
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _ticker.dispose();
    super.dispose();
  }
}
