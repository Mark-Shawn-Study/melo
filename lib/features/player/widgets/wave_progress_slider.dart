import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import '../../../shared/haptics/app_haptics.dart';

/// 播放页的波浪进度条。
///
/// 绘制算法移植自 Jetpack Compose Material3 的 `LinearWavyProgressIndicator`
/// （androidx.compose.material3 1.5.0-alpha22，Apache-2.0）：
/// 二次贝塞尔构造满振幅路径，按进度用 PathMetric 截段，再按振幅做 Y 轴缩放。
/// 交互层（拖动、滑块形变、进度平滑、触感）仍由本组件负责。
class WaveProgressSlider extends StatefulWidget {
  const WaveProgressSlider({
    super.key,
    required this.value,
    required this.playing,
    required this.activeColor,
    required this.inactiveColor,
    required this.thumbColor,
    required this.onChanged,
    required this.onChangeEnd,
  });

  /// 0~1 的播放进度。
  final double value;
  final bool playing;
  final Color activeColor;
  final Color inactiveColor;
  final Color thumbColor;
  final ValueChanged<double> onChanged;
  final ValueChanged<double> onChangeEnd;

  @override
  State<WaveProgressSlider> createState() => _WaveProgressSliderState();
}

class _WaveProgressSliderState extends State<WaveProgressSlider>
    with TickerProviderStateMixin {
  static const _height = 32.0;
  static const _edge = 8.0;

  /// 波长 40dp、波速 20dp/s，一个完整周期 2s（M3 默认值）。
  late final AnimationController _wave = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2000),
  );

  /// 振幅过渡：与 PixelPlayer / M3 一致，使用无回弹的弹簧，
  /// 而不是固定时长的曲线；中途反向时会保留速度，过渡更自然。
  late final AnimationController _amplitude;
  static final _amplitudeSpring = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 200,
    ratio: 1,
  );
  static const _thumbCurve = Cubic(0.4, 0.0, 0.2, 1.0);
  late final AnimationController _thumbMorph = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 250),
  );
  late final AnimationController _smooth = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 320),
  );

  double _fromValue = 0;
  double _toValue = 0;
  double _width = 1;
  double? _dragValue;
  int _lastHapticStep = -1;

  /// 波形路径只随宽度变化重建；振幅通过绘制参数缩放，避免每帧重算几何。
  final _pathCache = _WavePathCache();

  @override
  void initState() {
    super.initState();
    _fromValue = widget.value;
    _toValue = widget.value;
    _smooth.value = 1;
    _amplitude = AnimationController.unbounded(
      vsync: this,
      value: widget.playing ? 1 : 0,
    );
    if (widget.playing) {
      _wave.repeat();
    }
  }

  @override
  void didUpdateWidget(WaveProgressSlider oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.playing != widget.playing) {
      if (widget.playing) {
        _wave.repeat();
      } else {
        _wave.stop();
      }
      _animateWave(wavy: widget.playing && _dragValue == null);
    }

    if (_dragValue == null && (widget.value - _toValue).abs() > 0.0005) {
      final current = _displayValue;
      _fromValue = current;
      _toValue = widget.value;
      _smooth.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _wave.dispose();
    _amplitude.dispose();
    _thumbMorph.dispose();
    _smooth.dispose();
    super.dispose();
  }

  double get _displayValue {
    final drag = _dragValue;
    if (drag != null) {
      return drag;
    }
    return _fromValue + (_toValue - _fromValue) * _smooth.value;
  }

  double get _effectiveValue => _displayValue.clamp(0.0, 1.0).toDouble();

  double _valueFor(double dx) {
    final trackWidth = math.max(1.0, _width - _edge * 2);
    return ((dx - _edge) / trackWidth).clamp(0.0, 1.0).toDouble();
  }

  /// 展开/收拢波浪。
  ///
  /// 手动拖动时收成直线，松手后再展开。与 PixelPlayer 一样使用弹簧过渡：
  /// 只切换目标值，当前速度会被带入新的模拟，反向拖动时不会突然折断。
  void _animateWave({required bool wavy}) {
    final target = wavy ? 1.0 : 0.0;
    if (!_amplitude.isAnimating && (_amplitude.value - target).abs() < 0.001) {
      return;
    }
    _amplitude.animateWith(
      SpringSimulation(
        _amplitudeSpring,
        _amplitude.value,
        target,
        _amplitude.velocity,
      ),
    );
  }

  void _begin(double dx) {
    final value = _valueFor(dx);
    _thumbMorph.forward();
    _animateWave(wavy: false);
    _lastHapticStep = -1;
    _emitHaptic(value);
    setState(() {
      _dragValue = value;
    });
    widget.onChanged(value);
  }

  void _move(double dx) {
    if (_dragValue == null) {
      return;
    }
    final value = _valueFor(dx);
    _emitHaptic(value);
    setState(() => _dragValue = value);
    widget.onChanged(value);
  }

  void _end() {
    final value = _dragValue;
    if (value == null) {
      return;
    }
    _thumbMorph.reverse();
    _animateWave(wavy: widget.playing);
    setState(() {
      _dragValue = null;
      // 松手后直接停在用户选择的位置，避免回跳或补间扫动。
      _fromValue = value;
      _toValue = value;
      _smooth.value = 1;
    });
    widget.onChangeEnd(value);
  }

  void _emitHaptic(double value) {
    final step = (value * 20).floor();
    if (step == _lastHapticStep) {
      return;
    }
    _lastHapticStep = step;
    AppHaptics.selectionClick();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        _width = constraints.maxWidth;
        return Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: (event) => _begin(event.localPosition.dx),
          onPointerMove: (event) => _move(event.localPosition.dx),
          onPointerUp: (_) => _end(),
          onPointerCancel: (_) => _end(),
          child: AnimatedBuilder(
            animation: Listenable.merge([
              _wave,
              _amplitude,
              _thumbMorph,
              _smooth,
            ]),
            builder: (context, _) {
              return CustomPaint(
                size: Size(constraints.maxWidth, _height),
                painter: _WaveTrackPainter(
                  value: _effectiveValue,
                  wavePhase: _wave.value,
                  amplitude: _amplitude.value.clamp(0.0, 1.0).toDouble(),
                  thumbMorph: _thumbCurve.transform(_thumbMorph.value),
                  activeColor: widget.activeColor,
                  inactiveColor: widget.inactiveColor,
                  thumbColor: widget.thumbColor,
                  pathCache: _pathCache,
                ),
              );
            },
          ),
        );
      },
    );
  }
}

class _WaveTrackPainter extends CustomPainter {
  const _WaveTrackPainter({
    required this.value,
    required this.wavePhase,
    required this.amplitude,
    required this.thumbMorph,
    required this.activeColor,
    required this.inactiveColor,
    required this.thumbColor,
    required this.pathCache,
  });

  final double value;
  final double wavePhase;
  final double amplitude;
  final double thumbMorph;
  final Color activeColor;
  final Color inactiveColor;
  final Color thumbColor;
  final _WavePathCache pathCache;

  // 以下常量与 PixelPlayer 的 WavySliderExpressive 保持一致：
  // WaveHeight = 10dp、描边 5dp、波长 40dp、stop 3dp、滑块半径 8dp。
  static const _bandHeight = 10.0;
  static const _strokeWidth = 5.0;
  static const _wavelength = 40.0;
  static const _stopSize = 3.0;
  static const _thumbRadius = 8.0;

  @override
  void paint(Canvas canvas, Size size) {
    final width = size.width;
    if (width <= 1) {
      return;
    }

    final centerY = size.height / 2;
    final bandTop = (size.height - _bandHeight) / 2;
    final halfHeight = _bandHeight / 2;
    const cap = _strokeWidth / 2;

    final trackWidth = math.max(1.0, width - _thumbRadius * 2);
    final headX = _thumbRadius + trackWidth * value;

    // PixelPlayer 的 gap 计算：静止时 6dp，拖动时收窄到滑块半宽 + 1.2dp，
    // 再乘 2 并按振幅做补偿。
    final halfThumb =
        _thumbRadius * (1 - thumbMorph) + (_strokeWidth * 0.6) * thumbMorph;
    final dynamicGap = 6.0 + ((halfThumb + 1.2) - 6.0) * thumbMorph;
    final gapSize = 2 * dynamicGap * (1 + 0.1573 * amplitude * amplitude);

    final activePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = _strokeWidth
      ..strokeCap = StrokeCap.round
      ..color = activeColor;
    final trackPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = _strokeWidth
      ..strokeCap = StrokeCap.round
      ..color = inactiveColor;

    canvas.save();
    canvas.translate(0, bandTop);

    final tail = math.min(cap, width / 2);
    final head = headX.clamp(cap, math.max(cap, width - cap)).toDouble();

    // 轨道：从右端画到进度端点 + 自适应间距；进度接近起点时间距收窄。
    final adjustedGap = headX < cap ? 0.0 : math.min(headX - cap, gapSize);
    final spacing = headX >= cap ? adjustedGap + cap * 2 : adjustedGap;
    final trackStart = math.max(cap, head + spacing);
    final trackEnd = width - cap;
    if (trackEnd > trackStart + 0.01) {
      canvas.drawLine(
        Offset(trackEnd, halfHeight),
        Offset(trackStart, halfHeight),
        trackPaint,
      );
    }

    // 进度路径：从满振幅波形中截取当前进度段。
    // 振幅直接烘焙进路径几何，而不是缩放画布——缩放画布会让描边一起变细，
    // 收拢到 0 时线条先消失再以直线闪现。现在描边始终保持 5dp，波峰平滑
    // 收拢成与暂停态完全一致的直线。
    if (value > 0 && head > tail + 0.01) {
      final waveShift = wavePhase * _wavelength;
      final path = pathCache.fullPath(width, halfHeight, amplitude);
      // 按路径长度截取 [tail, head] 这一段，而不是裁剪一条平移后的完整波形。
      // 这样两端都是真正的圆头描边，不会被画布边缘切平。
      final metric = path.computeMetrics().first;
      final scale = metric.length / (path.getBounds().width + 1e-6);
      final startDistance = ((tail + waveShift) * scale).clamp(
        0.0,
        metric.length,
      );
      final endDistance = ((head + waveShift) * scale).clamp(
        0.0,
        metric.length,
      );
      if (endDistance > startDistance) {
        final segment = metric.extractPath(startDistance, endDistance);
        canvas.save();
        canvas.translate(-waveShift, 0);
        canvas.drawPath(segment, activePaint);
        canvas.restore();
      }
    }

    _drawStopIndicator(canvas, width, halfHeight);
    canvas.restore();

    // 滑块覆盖在进度端点上。
    final thumbWidth = _thumbRadius * 2 - 10 * thumbMorph;
    final thumbHeight = _thumbRadius * 2 + 8 * thumbMorph;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(headX, centerY),
          width: thumbWidth,
          height: thumbHeight,
        ),
        Radius.circular(thumbWidth / 2),
      ),
      Paint()..color = thumbColor,
    );
  }

  /// 轨道末端的 stop 圆点，随进度接近 100% 收缩至消失。
  void _drawStopIndicator(Canvas canvas, double width, double halfHeight) {
    var stopSize = math.min(_strokeWidth, _stopSize);
    final xOffset = stopSize == _strokeWidth ? 0.0 : _strokeWidth / 4;
    var indicatorX = width - stopSize - xOffset;
    final progressX = width * value + _strokeWidth / 2;
    if (indicatorX <= progressX) {
      stopSize = math.max(0.0, stopSize - (progressX - indicatorX));
      indicatorX = progressX;
    }
    if (stopSize <= 0) {
      return;
    }
    canvas.drawCircle(
      Offset(indicatorX + stopSize / 2, halfHeight),
      stopSize / 2,
      Paint()..color = activeColor,
    );
  }

  @override
  bool shouldRepaint(covariant _WaveTrackPainter oldDelegate) {
    return value != oldDelegate.value ||
        wavePhase != oldDelegate.wavePhase ||
        amplitude != oldDelegate.amplitude ||
        thumbMorph != oldDelegate.thumbMorph ||
        activeColor != oldDelegate.activeColor ||
        inactiveColor != oldDelegate.inactiveColor ||
        thumbColor != oldDelegate.thumbColor;
  }
}

/// 波形路径缓存：宽度与振幅不变时直接复用，避免每帧重新构造路径。
class _WavePathCache {
  double? _width;
  double? _halfHeight;
  double? _amplitude;
  Path? _path;

  Path fullPath(double width, double halfHeight, double amplitude) {
    final cached = _path;
    if (cached != null &&
        _width == width &&
        _halfHeight == halfHeight &&
        _amplitude == amplitude) {
      return cached;
    }
    final path = Path()..moveTo(0, halfHeight);
    const halfWavelength = _WaveTrackPainter._wavelength / 2;
    var anchorX = halfWavelength;
    var controlX = halfWavelength / 2;
    var controlOffset =
        _WaveTrackPainter._bandHeight - _WaveTrackPainter._strokeWidth;
    final limit = width + _WaveTrackPainter._wavelength * 2;
    while (anchorX <= limit) {
      path.quadraticBezierTo(
        controlX,
        halfHeight + controlOffset * amplitude,
        anchorX,
        halfHeight,
      );
      anchorX += halfWavelength;
      controlX += halfWavelength;
      controlOffset = -controlOffset;
    }
    _width = width;
    _halfHeight = halfHeight;
    _amplitude = amplitude;
    _path = path;
    return path;
  }
}
