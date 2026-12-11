import 'dart:math' as math;

import 'package:flutter/animation.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

import '../../../core/diagnostics/lyrics_diagnostics.dart';

/// 歌词行切换的动效参数。
///
/// 位移与缩放使用与 applemusic-like-lyrics 一致的弹簧参数；透明度仍用
/// 固定延迟/时长的补间，因为参考实现的透明度由 CSS transition 完成。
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
  static const maxBlurSigma = 4.0;

  /// 行切换的透明度过渡。行会提前激活，这里不再需要长延迟。
  static const activeAlphaDelayMs = 0;
  static const activeAlphaDurationMs = 220;
  static const inactiveAlphaDelayMs = 0;
  static const inactiveAlphaDurationMs = 280;

  /// 行位移弹簧，参数对齐 AMLL 的 `posYSpringParams`。
  static const posYSpring = _SpringParams(
    mass: 0.9,
    damping: 15,
    stiffness: 90,
  );

  /// 行缩放弹簧，参数对齐 AMLL 的 `scaleSpringParams`。
  static const scaleSpring = _SpringParams(
    mass: 2,
    damping: 25,
    stiffness: 100,
  );

  /// 当前行下方各行按距离递增延迟，最多错开四行。
  static const lineStaggerUnitMs = 25.0;
  static const lineStaggerMaxDistance = 4;

  /// 透明度曲线。
  static const alphaCurve = Cubic(0.39, 0.575, 0.565, 1);

  /// 按距离计算强调度：当前行 1.0，相邻行 0.36，逐行衰减到 0.12。
  ///
  /// 相邻行需要在轻微模糊下仍然可读，因此比参考实现的 0.2 更亮；
  /// 当前行未唱部分的亮度由遮罩控制（约 0.4），仍保持更高一级。
  static double emphasisAt(int distance) {
    if (distance <= 0) {
      return 1;
    }
    final value = 0.36 - 0.05 * (distance - 1);
    return value < minEmphasis ? minEmphasis : value;
  }

  /// 按距离计算模糊半径：相邻行仅轻微模糊，越远越重，到达上限后封顶。
  ///
  /// 参考实现用 2px 起步，相邻歌词很难辨认；这里从 0.8px 起步，
  /// 每远一行增加 0.42px，约 9 行后到达 4px 上限。
  static double blurForDistance(int distance) {
    if (distance <= 0) {
      return 0;
    }
    final value = 0.8 + 0.42 * (distance - 1);
    return value > maxBlurSigma ? maxBlurSigma : value;
  }

  /// 当前行下方第 [distanceBelow] 行的位移弹簧延迟。
  static int staggerDelayMs(int distanceBelow) {
    final n = distanceBelow.clamp(0, lineStaggerMaxDistance);
    if (n == 0) {
      return 0;
    }
    // 25ms 为单位累加：25, 44, 56, 63。
    return (lineStaggerUnitMs * 0.25 * (5 * n - n * (n + 1) / 2)).round();
  }
}

/// 弹簧参数。
class _SpringParams {
  const _SpringParams({
    required this.mass,
    required this.damping,
    required this.stiffness,
  });

  final double mass;
  final double damping;
  final double stiffness;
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

/// 解析式弹簧。
///
/// 直接用解析解按经过时间求位置，帧率波动不会改变运动轨迹；参数与
/// applemusic-like-lyrics 的 `utils/spring.ts` 保持一致。
class _Spring {
  _Spring(this._current, this.params)
    : _target = _current,
      _time = 0,
      _solver = ((_) => _current),
      _velocity = ((_) => 0),
      _velocity2 = ((_) => 0);

  final _SpringParams params;

  double _current;
  double _target;
  double _time;
  double Function(double) _solver;
  double Function(double) _velocity;
  double Function(double) _velocity2;
  ({double position, double time})? _queued;

  double get current => _current;

  bool get arrived =>
      (_target - _current).abs() < 0.01 &&
      _velocity(_time).abs() < 0.01 &&
      _velocity2(_time).abs() < 0.01 &&
      _queued == null;

  void setPosition(double position) {
    _target = position;
    _current = position;
    _time = 0;
    _queued = null;
    _solver = ((_) => position);
    _velocity = ((_) => 0);
    _velocity2 = ((_) => 0);
  }

  void setTarget(double target, {int delayMs = 0}) {
    if (delayMs <= 0 && (_target - target).abs() < 0.001) {
      _queued = null;
      return;
    }
    if (delayMs > 0) {
      _queued = (position: target, time: delayMs / 1000);
      return;
    }
    _queued = null;
    _target = target;
    _resetSolver();
  }

  void update(double dtSeconds) {
    if (dtSeconds <= 0) {
      return;
    }
    _time += dtSeconds;
    _current = _solver(_time);
    final queued = _queued;
    if (queued != null) {
      final remaining = queued.time - dtSeconds;
      if (remaining <= 0) {
        _queued = null;
        _target = queued.position;
        _resetSolver();
      } else {
        _queued = (position: queued.position, time: remaining);
      }
    }
    if (arrived) {
      setPosition(_target);
    }
  }

  /// 立即落到目标位置，用于停止计时前的收尾。
  void snap() => setPosition(_target);

  void _resetSolver() {
    final velocity = _velocity(_time);
    _time = 0;
    _solver = _solveSpring(_current, velocity, _target, params);
    _velocity = (t) => _derivative(_solver)(t);
    _velocity2 = (t) => _derivative(_velocity)(t);
  }
}

/// 弹簧的解析解：欠阻尼用正余弦，临界/过阻尼用指数。
double Function(double) _solveSpring(
  double from,
  double velocity,
  double to,
  _SpringParams params,
) {
  final delta = to - from;
  final dampingRatio =
      params.damping / (2 * math.sqrt(params.stiffness * params.mass));
  if (dampingRatio >= 1.0) {
    final angularFrequency = -math.sqrt(params.stiffness / params.mass);
    final leftover = -angularFrequency * delta - velocity;
    return (t) => to - (delta + t * leftover) * math.exp(t * angularFrequency);
  }

  final dampingFrequency = math.sqrt(
    4 * params.mass * params.stiffness - params.damping * params.damping,
  );
  final leftover =
      (params.damping * delta - 2 * params.mass * velocity) / dampingFrequency;
  final dfm = 0.5 * dampingFrequency / params.mass;
  final dm = -0.5 * params.damping / params.mass;
  return (t) =>
      to -
      (math.cos(t * dfm) * delta + math.sin(t * dfm) * leftover) *
          math.exp(t * dm);
}

/// 数值求导，用于弹簧的速度与加速度。
double Function(double) _derivative(double Function(double) f) {
  const h = 0.001;
  return (x) => (f(x + h) - f(x - h)) / (2 * h);
}

class _LineMotion {
  const _LineMotion({
    required this.alpha,
    required this.scale,
    required this.offset,
  });

  final _Tween alpha;
  final _Spring scale;
  final _Spring offset;
}

/// 歌词行的动效时间轴。
///
/// 行切换时一次性锚定所有行的目标值，之后每帧推进透明度补间与弹簧，
/// 行组件只需在绘制/布局阶段读取数值。
class LyricsMotion extends ChangeNotifier {
  LyricsMotion({required TickerProvider vsync}) {
    _ticker = vsync.createTicker(_onTick);
  }

  /// 弹簧收尾的硬上限，避免极端数值让计时器一直运行。
  static const _springDeadlineMs = 1600;

  late final Ticker _ticker;

  List<_LineMotion> _lines = const [];
  int _activeIndex = -1;
  int _elapsedMs = 0;
  int _alphaEndMs = 0;
  Duration _lastElapsed = Duration.zero;
  bool _disposed = false;

  /// 当前高亮行，-1 表示尚未定位。
  int get activeIndex => _activeIndex;

  /// 是否正在过渡。
  bool get isAnimating => _ticker.isActive;

  /// 当前行的透明度。
  double alphaAt(int index) =>
      _valueAt(index, (line) => line.alpha.at(_elapsedMs));

  /// 当前行的缩放比例。
  double scaleAt(int index) {
    if (index < 0 || index >= _lines.length) {
      return LyricsMotionSpec.activeScale;
    }
    return _lines[index].scale.current / 100;
  }

  /// 当前行的纵向补偿位移（滚动跳转后的残余量）。
  double offsetAt(int index) => _valueAt(index, (line) => line.offset.current);

  /// 当前行的模糊半径，由它到当前行的距离推导。
  double blurAt(int index) {
    if (_activeIndex < 0 || index < 0) {
      return 0;
    }
    return LyricsMotionSpec.blurForDistance((index - _activeIndex).abs());
  }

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
        scale: _Spring(
          (index == activeIndex
                  ? LyricsMotionSpec.activeScale
                  : LyricsMotionSpec.inactiveScale) *
              100,
          LyricsMotionSpec.scaleSpring,
        ),
        offset: _Spring(0, LyricsMotionSpec.posYSpring),
      );
    });
    _stop();
    notifyListeners();
  }

  /// 开始一次行切换。
  ///
  /// [scrollDelta] 是本次滚动跳转的位移，各行先抵消它再弹回 0，
  /// 于是列表可以立即跳到目标位置，而视觉上仍平滑移动。
  void begin({
    required int lineCount,
    required int activeIndex,
    required double scrollDelta,
  }) {
    if (lineCount <= 0) {
      settle(0);
      return;
    }

    LyricsDiagnostics.log('motion.begin', {
      'active': activeIndex,
      'lineCount': lineCount,
      'scrollDelta': scrollDelta,
    });

    final lines = <_LineMotion>[];
    var alphaEnd = 0;

    for (var index = 0; index < lineCount; index++) {
      final previous = index < _lines.length ? _lines[index] : null;
      final distance = (index - activeIndex).abs();
      final becomingActive = index == activeIndex;

      final alpha = LyricsMotionSpec.emphasisAt(distance);
      final previousAlpha = previous?.alpha.at(_elapsedMs) ?? alpha;
      // 激活行的未唱部分会被遮罩乘上 activeMaskAlpha；整行透明度的起点
      // 先除以它，表观亮度就能从非激活状态连续过渡，不会先暗一下。
      final alphaFrom = becomingActive
          ? math.min(1.0, previousAlpha / LyricsMotionSpec.activeMaskAlpha)
          : previousAlpha;
      final targetScale =
          (becomingActive
              ? LyricsMotionSpec.activeScale
              : LyricsMotionSpec.inactiveScale) *
          100;

      // 缩放弹簧沿用上一帧的状态，位移弹簧先把滚动跳转量抵消掉。
      final scale =
          previous?.scale ?? _Spring(targetScale, LyricsMotionSpec.scaleSpring);
      scale.setTarget(targetScale);

      final offset =
          previous?.offset ?? _Spring(0, LyricsMotionSpec.posYSpring);
      offset.setPosition(offset.current + scrollDelta);
      offset.setTarget(
        0,
        delayMs: index > activeIndex
            ? LyricsMotionSpec.staggerDelayMs(index - activeIndex)
            : 0,
      );

      final alphaTween = _Tween(
        from: alphaFrom,
        to: alpha,
        delay: becomingActive
            ? LyricsMotionSpec.activeAlphaDelayMs
            : LyricsMotionSpec.inactiveAlphaDelayMs,
        duration: becomingActive
            ? LyricsMotionSpec.activeAlphaDurationMs
            : LyricsMotionSpec.inactiveAlphaDurationMs,
        curve: LyricsMotionSpec.alphaCurve,
      );

      lines.add(_LineMotion(alpha: alphaTween, scale: scale, offset: offset));
      alphaEnd = math.max(alphaEnd, alphaTween.endMs);
    }

    _lines = lines;
    _activeIndex = activeIndex;
    _elapsedMs = 0;
    _alphaEndMs = alphaEnd;
    _lastElapsed = Duration.zero;
    // 重新计时，保证每段过渡都从 0 开始；中断时弹簧保留当前速度。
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
    _alphaEndMs = 0;
    _lastElapsed = Duration.zero;
  }

  void _onTick(Duration elapsed) {
    if (_disposed || !_ticker.isActive) {
      return;
    }
    final dt = elapsed - _lastElapsed;
    _lastElapsed = elapsed;
    _elapsedMs = elapsed.inMilliseconds;

    var arrived = true;
    for (final line in _lines) {
      line.scale.update(dt.inMicroseconds / 1e6);
      line.offset.update(dt.inMicroseconds / 1e6);
      arrived = arrived && line.scale.arrived && line.offset.arrived;
    }

    if ((_elapsedMs >= _alphaEndMs && arrived) ||
        _elapsedMs >= _springDeadlineMs) {
      for (final line in _lines) {
        line.scale.snap();
        line.offset.snap();
      }
      _ticker.stop();
    }

    if (_activeIndex >= 0 && LyricsDiagnostics.throttle('motion.tick')) {
      final previous = _activeIndex > 0 ? _activeIndex - 1 : null;
      LyricsDiagnostics.log('motion.tick', {
        'active': _activeIndex,
        'elapsedMs': _elapsedMs,
        'alphaEndMs': _alphaEndMs,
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
