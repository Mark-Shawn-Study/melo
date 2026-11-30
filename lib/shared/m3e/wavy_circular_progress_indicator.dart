import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Material 3 Expressive 环形波浪进度指示器。
///
/// 从 M3E 规范（Android `WavyProgressIndicator`）移植：轨道为平滑圆弧，
/// 进度部分沿圆弧做正弦波动，首尾圆头，且与轨道之间留出缺口。
/// 仅支持确定进度；[animate] 为 true 时波浪持续流动。
class WavyCircularProgressIndicator extends StatefulWidget {
  const WavyCircularProgressIndicator({
    super.key,
    required this.value,
    this.size = 56,
    this.strokeWidth = 3,
    this.waveAmplitude = 1.5,
    this.wavelength = 20,
    this.gap = 4,
    this.color,
    this.trackColor,
    this.animate = true,
    this.child,
  });

  /// 进度，0..1。
  final double value;

  /// 指示器外径，波浪与描边都包含在内。
  final double size;

  /// 轨道宽度。
  final double strokeWidth;

  /// 波浪振幅（单侧）。
  final double waveAmplitude;

  /// 波浪波长。
  final double wavelength;

  /// 进度头部与剩余轨道之间的缺口。
  final double gap;

  final Color? color;
  final Color? trackColor;

  /// 是否让波浪持续流动。
  final bool animate;

  /// 居中显示在内圈的内容，例如歌曲封面。
  final Widget? child;

  @override
  State<WavyCircularProgressIndicator> createState() =>
      _WavyCircularProgressIndicatorState();
}

class _WavyCircularProgressIndicatorState
    extends State<WavyCircularProgressIndicator>
    with TickerProviderStateMixin {
  static const _settleDuration = Duration(milliseconds: 280);
  static const _waveFadeDuration = Duration(milliseconds: 320);

  late final AnimationController _wave;
  late final AnimationController _waveScale;
  late final AnimationController _progress;

  @override
  void initState() {
    super.initState();
    // 与播放页 WaveProgressSlider 的波浪节奏对齐：一个波长 2s。
    _wave = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    );
    _waveScale = AnimationController(
      vsync: this,
      duration: _waveFadeDuration,
      value: widget.animate ? 1 : 0,
    );
    if (widget.animate) {
      _wave.repeat();
    }
    _progress = AnimationController(
      vsync: this,
      duration: _settleDuration,
      value: widget.value.clamp(0.0, 1.0),
    );
  }

  @override
  void didUpdateWidget(WavyCircularProgressIndicator oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.animate != oldWidget.animate) {
      // 暂停时振幅平滑收敛为 0，播放时再平滑涨起。
      _waveScale.animateTo(
        widget.animate ? 1 : 0,
        duration: _waveFadeDuration,
        curve: Curves.easeInOutCubic,
      );
      if (widget.animate) {
        _wave.repeat();
      } else {
        _wave.stop();
      }
    }
    if (widget.value != oldWidget.value) {
      _progress.animateTo(
        widget.value.clamp(0.0, 1.0),
        duration: _settleDuration,
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  void dispose() {
    _wave.dispose();
    _waveScale.dispose();
    _progress.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: CustomPaint(
        painter: _WavyRingPainter(
          phase: _wave,
          amplitudeScale: _waveScale,
          progress: _progress,
          color: widget.color ?? scheme.primary,
          trackColor:
              widget.trackColor ?? scheme.primary.withValues(alpha: 0.18),
          strokeWidth: widget.strokeWidth,
          amplitude: widget.waveAmplitude,
          wavelength: widget.wavelength,
          gap: widget.gap,
        ),
        child: Center(child: widget.child),
      ),
    );
  }
}

class _WavyRingPainter extends CustomPainter {
  _WavyRingPainter({
    required this.phase,
    required this.amplitudeScale,
    required this.progress,
    required this.color,
    required this.trackColor,
    required this.strokeWidth,
    required this.amplitude,
    required this.wavelength,
    required this.gap,
  }) : super(repaint: Listenable.merge([phase, amplitudeScale, progress]));

  /// 0..1 循环，一个周期对应波浪前进一个波长。
  final Animation<double> phase;

  /// 0..1 的振幅系数，播放状态切换时平滑过渡。
  final Animation<double> amplitudeScale;

  /// 0..1 的进度，切换时由控制器做平滑过渡。
  final Animation<double> progress;

  final Color color;
  final Color trackColor;
  final double strokeWidth;
  final double amplitude;
  final double wavelength;
  final double gap;

  @override
  void paint(Canvas canvas, Size size) {
    final value = progress.value.clamp(0.0, 1.0);
    final radius = size.shortestSide / 2 - strokeWidth / 2 - amplitude;
    if (radius <= 0) {
      return;
    }

    final center = size.center(Offset.zero);
    final sweep = 360 * value;
    final circumference = 2 * math.pi * radius;
    final gapDeg = ((gap + strokeWidth) / circumference) * 360;
    // 波浪只在中间区间出现，贴近两端时通过平滑曲线收敛为平直圆弧。
    final waveAmplitude = amplitude * amplitudeScale.value * _edgeFade(value);
    final phaseRad = -phase.value * 2 * math.pi;

    if (value > 0) {
      canvas.drawPath(
        _arcPath(
          center: center,
          radius: radius,
          startDeg: -90,
          endDeg: -90 + sweep,
          amplitude: waveAmplitude,
          phaseRad: phaseRad,
        ),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..color = color,
      );
    }

    final trackFrom = -90 + sweep + (value > 0 ? gapDeg : 0);
    final trackTo = 270.0 - (value < 1 ? gapDeg : 0);
    if (value < 1 && trackTo - trackFrom > 0.5) {
      canvas.drawPath(
        _arcPath(
          center: center,
          radius: radius,
          startDeg: trackFrom,
          endDeg: trackTo,
          amplitude: 0,
          phaseRad: 0,
        ),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth
          ..strokeCap = StrokeCap.round
          ..color = trackColor,
      );
    }
  }

  /// 波浪振幅在进度两端渐进出现/消失的系数，避免阈值处振幅突变。
  ///
  /// 0.05 之前为 0，0.05→0.10 平滑升至 1；0.90 之前保持 1，
  /// 0.90→0.95 平滑降回 0，使进入/离开波浪区时没有跳变。
  static double _edgeFade(double value) {
    return _smoothstep(0.05, 0.10, value) *
        (1 - _smoothstep(0.90, 0.95, value));
  }

  static double _smoothstep(double edge0, double edge1, double x) {
    final t = ((x - edge0) / (edge1 - edge0)).clamp(0.0, 1.0);
    return t * t * (3 - 2 * t);
  }

  /// 沿圆弧采样生成路径；有振幅时按正弦径向偏移。
  Path _arcPath({
    required Offset center,
    required double radius,
    required double startDeg,
    required double endDeg,
    required double amplitude,
    required double phaseRad,
  }) {
    final path = Path();
    // 整数个波长，保证首尾波形连续。
    final waveNumber = math.max(3, (2 * math.pi * radius / wavelength).round());
    final waveK = waveNumber.toDouble();
    // 约每 2dp 采样一个点。
    final stepDeg = math.max(0.5, 2 / radius * 180 / math.pi);

    var first = true;
    for (var a = startDeg; ; a += stepDeg) {
      final angle = math.min(a, endDeg);
      final rad = angle * math.pi / 180;
      final r = radius + amplitude * math.sin(waveK * rad + phaseRad);
      final point = Offset(
        center.dx + r * math.cos(rad),
        center.dy + r * math.sin(rad),
      );
      if (first) {
        path.moveTo(point.dx, point.dy);
        first = false;
      } else {
        path.lineTo(point.dx, point.dy);
      }
      if (angle >= endDeg) {
        break;
      }
    }
    return path;
  }

  @override
  bool shouldRepaint(_WavyRingPainter oldDelegate) {
    return oldDelegate.color != color ||
        oldDelegate.trackColor != trackColor ||
        oldDelegate.strokeWidth != strokeWidth ||
        oldDelegate.amplitude != amplitude ||
        oldDelegate.wavelength != wavelength ||
        oldDelegate.gap != gap;
  }
}
