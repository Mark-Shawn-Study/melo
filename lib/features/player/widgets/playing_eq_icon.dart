import 'dart:math' as math;

import 'package:flutter/material.dart';

/// 三根正弦律动条，暂停时收拢成圆点。
class PlayingEqIcon extends StatefulWidget {
  const PlayingEqIcon({
    super.key,
    this.playing = true,
    this.color,
    this.size = const Size(18, 16),
  });

  final bool playing;
  final Color? color;
  final Size size;

  @override
  State<PlayingEqIcon> createState() => _PlayingEqIconState();
}

class _PlayingEqIconState extends State<PlayingEqIcon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3600),
  );

  var _reduceMotion = false;

  @override
  void initState() {
    super.initState();
    if (widget.playing) {
      _controller.repeat();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (reduceMotion == _reduceMotion) {
      return;
    }
    _reduceMotion = reduceMotion;
    if (reduceMotion) {
      _controller.stop();
    } else if (widget.playing && !_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void didUpdateWidget(covariant PlayingEqIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.playing == widget.playing) {
      return;
    }
    if (widget.playing && !_reduceMotion) {
      _controller.repeat();
    } else {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.color ?? Theme.of(context).colorScheme.primary;

    return SizedBox.fromSize(
      size: widget.size,
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(begin: 0, end: widget.playing ? 1 : 0),
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
        builder: (context, activity, child) {
          return AnimatedBuilder(
            animation: _controller,
            builder: (context, child) {
              return CustomPaint(
                painter: _EqPainter(
                  phase: _controller.value,
                  activity: _reduceMotion ? (widget.playing ? 1 : 0) : activity,
                  color: color,
                  reduceMotion: _reduceMotion,
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class _EqPainter extends CustomPainter {
  const _EqPainter({
    required this.phase,
    required this.activity,
    required this.color,
    required this.reduceMotion,
  });

  final double phase;
  final double activity;
  final Color color;
  final bool reduceMotion;

  static const _bars = 3;
  static const _gapFraction = 0.30;
  static const _staticValues = [0.45, 0.9, 0.35];

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) {
      return;
    }

    final barWidth = size.width / (_bars + (_bars - 1) * (1 + _gapFraction));
    final gap = barWidth * _gapFraction;
    final paint = Paint()..color = color;

    for (var index = 0; index < _bars; index++) {
      final wave = reduceMotion
          ? _staticValues[index]
          : (math.sin(phase * 2 * math.pi * (index + 1) + index * 0.9) + 1) / 2;
      final eased = wave * wave * (3 - 2 * wave);
      final barHeight = size.height * (0.28 + 0.72 * eased);
      final height = barWidth + (barHeight - barWidth) * activity;
      final top = (size.height - height) / 2;
      final left = index * (barWidth + gap);

      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(left, top, barWidth, height),
          Radius.circular(barWidth / 2),
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _EqPainter oldDelegate) {
    return oldDelegate.phase != phase ||
        oldDelegate.activity != activity ||
        oldDelegate.color != color ||
        oldDelegate.reduceMotion != reduceMotion;
  }
}
