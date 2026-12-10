import 'dart:math' as math;

import 'package:flutter/animation.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

import '../../../core/diagnostics/lyrics_diagnostics.dart';

/// 歌词行切换的动效参数，数值对齐 SPICaMusic 的 `LyricUIConstants`。
abstract final class LyricsMotionSpec {
  /// 强调度下限，决定远处行最暗的程度。
  static const minEmphasis = 0.12;

  /// 当前行的缩放比例。
  ///
  /// 对齐 Apple Music 的做法：当前行保持原大，远处行轻微缩小，
  /// 用 3% 的相对差制造层级，而不是把当前行放大 8%。
  static const activeScale = 1.0;

  /// 非当前行的缩放比例。
  static const inactiveScale = 0.97;

  /// 激活行遮罩里未唱部分的透明度。
  ///
  /// 对齐 applemusic-like-lyrics 的亮度层：当前行未唱约 0.4，非当前行约
  /// 0.2。激活时会先在整行透明度上补偿这个系数，使未唱部分的表观亮度从
  /// 非激活行的亮度平滑过渡，而不是先变暗再变亮。
  static const activeMaskAlpha = 0.4;

  /// 远处行的最大模糊半径（逻辑像素）。
  static const maxBlurSigma = 3.5;

  /// 行切换的缩放/透明度过渡。行会提前激活，这里不再需要长延迟。
  static const activeScaleDelayMs = 0;
  static const activeScaleDurationMs = 320;
  static const inactiveScaleDelayMs = 0;
  static const inactiveScaleDurationMs = 280;
  static const activeAlphaDelayMs = 0;
  static const activeAlphaDurationMs = 220;
  static const inactiveAlphaDelayMs = 0;
  static const inactiveAlphaDurationMs = 280;

  /// 位移时长随相邻行间隔在区间内线性变化。
  ///
  /// 行激活最多提前 600ms，位移需要在第一个词开始前基本落位，
  /// 因此上限取 520ms。
  static const lineMoveMinDurationMs = 380;
  static const lineMoveMaxDurationMs = 520;
  static const lineGapMinMs = 200;
  static const lineGapMaxMs = 750;

  /// 当前行下方各行按距离递增延迟，最多错开四行。
  static const lineStaggerUnitMs = 25.0;
  static const lineStaggerMaxDistance = 4;

  /// 位移曲线：先缓后快再减速。
  static const moveCurve = Cubic(0.4, 0.1, 0, 1);

  /// 透明度曲线。
  static const alphaCurve = Cubic(0.39, 0.575, 0.565, 1);

  /// 按距离计算强调度：当前行 1.0，相邻行约 0.2，逐行衰减到 0.12。
  ///
  /// 当前行未唱部分的亮度由遮罩控制（约 0.4），这里只负责整行层级，
  /// 因此非当前行的系数要明显低于当前行。
  static double emphasisAt(int distance) {
    if (distance <= 0) {
      return 1;
    }
    final value = 0.2 - 0.03 * (distance - 1);
    return value < minEmphasis ? minEmphasis : value;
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
    LyricsDiagnostics.log('motion.settle', {
      'lineCount': lineCount,
      'active': activeIndex,
    });
    _activeIndex = activeIndex;
    _lines = List.generate(lineCount, (index) {
      // 尚未定位时没有当前行，所有行都按非当前行处理。
      final distance = index == activeIndex
          ? 0
          : (activeIndex < 0 ? index + 1 : (index - activeIndex).abs());
      return _LineMotion(
        alpha: _settled(LyricsMotionSpec.emphasisAt(distance)),
        scale: _settled(
          index == activeIndex
              ? LyricsMotionSpec.activeScale
              : LyricsMotionSpec.inactiveScale,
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

    LyricsDiagnostics.log('motion.begin', {
      'active': activeIndex,
      'lineCount': lineCount,
      'scrollDelta': scrollDelta,
      'moveDurationMs': moveDurationMs,
    });

    final now = _elapsedMs;
    final lines = <_LineMotion>[];
    var end = 0;

    for (var index = 0; index < lineCount; index++) {
      final previous = index < _lines.length ? _lines[index] : null;
      final distance = (index - activeIndex).abs();
      final becomingActive = index == activeIndex;

      final alpha = LyricsMotionSpec.emphasisAt(distance);
      final previousAlpha = previous?.alpha.at(now) ?? alpha;
      // 激活行的未唱部分会被遮罩乘上 activeMaskAlpha；整行透明度的起点
      // 先除以它，表观亮度就能从非激活状态连续过渡，不会先暗一下。
      final alphaFrom = becomingActive
          ? math.min(1.0, previousAlpha / LyricsMotionSpec.activeMaskAlpha)
          : previousAlpha;
      final scale = becomingActive
          ? LyricsMotionSpec.activeScale
          : LyricsMotionSpec.inactiveScale;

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
          from: alphaFrom,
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
    if (_activeIndex >= 0 && LyricsDiagnostics.throttle('motion.tick')) {
      final previous = _activeIndex > 0 ? _activeIndex - 1 : null;
      LyricsDiagnostics.log('motion.tick', {
        'active': _activeIndex,
        'elapsedMs': _elapsedMs,
        'endMs': _endMs,
        'aAlpha': alphaAt(_activeIndex),
        'aScale': scaleAt(_activeIndex),
        'aOffset': offsetAt(_activeIndex),
        'aBlur': blurAt(_activeIndex),
        if (previous != null) 'pAlpha': alphaAt(previous),
        if (previous != null) 'pScale': scaleAt(previous),
      });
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
