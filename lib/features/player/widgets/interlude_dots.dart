import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/lyrics/lyric_interlude.dart';
import 'lyrics_clock.dart';

/// 间奏三点动画。
///
/// 动效参数对齐 applemusic-like-lyrics 的 `InterludeDots`：
/// 容器呼吸缩放、三颗圆点依次点亮、结束前放大蓄力再缩小淡出。
/// 时间基准直接取帧级播放时钟，暂停时自然冻结。
class LyricInterludeDots extends StatelessWidget {
  const LyricInterludeDots({
    super.key,
    required this.interlude,
    required this.clock,
    required this.color,
    required this.fontSize,
    this.timeOffset = Duration.zero,
  });

  final LyricInterlude interlude;
  final LyricsClock clock;
  final Color color;
  final double fontSize;
  final Duration timeOffset;

  /// 间奏点占用的行高；对齐歌词行的间距，避免出现又一处突兀的留白。
  static double rowHeight(double fontSize) => fontSize * 1.45;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: rowHeight(fontSize),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: CustomPaint(
          painter: _InterludeDotsPainter(
            interlude: interlude,
            clock: clock,
            color: color,
            fontSize: fontSize,
            timeOffset: timeOffset,
          ),
          child: const SizedBox.expand(),
        ),
      ),
    );
  }
}

const _enterHoldMs = 500.0;
const _exitPhase1Ms = 750.0;
const _exitPhase2Ms = 250.0;
const _exitTotalMs = _exitPhase1Ms + _exitPhase2Ms;
const _exitFadeMs = 250.0;
const _enterFadeMs = 180.0;
const _dotEnterFadeMs = 750.0;
const _dotEnterStaggerMs = 80.0;
const _dotEnterTotalMs = 2 * _dotEnterStaggerMs + _dotEnterFadeMs;
const _breatheBasePeriodMs = 4000.0;
const _fallbackHoldThresholdMs = 3000.0;
const _dot3TrailingMs = 750.0;
const _maxScale = 1.25;
const _minScale = 0.4;
const _inactiveDotOpacity = 0.2;
const _activeDotOpacity = 0.9;

const _lightingEasing = Cubic(0.56, 0.01, 0.45, 1);
const _enterFadeEasing = Cubic(0.59, 0.02, 0.07, 1);
const _exitPhase1Easing = Cubic(0.14, 0.06, 0.25, 1);
const _exitPhase2Easing = Cubic(0.29, 0.03, 1, 0.38);
const _exitFadeEasing = Cubic(0.43, 0.08, 0.83, 0.31);

class _DotsSnapshot {
  const _DotsSnapshot({
    required this.opacities,
    required this.scale,
    required this.opacity,
  });

  final List<double> opacities;
  final double scale;
  final double opacity;
}

class _InterludeDotsPainter extends CustomPainter {
  _InterludeDotsPainter({
    required this.interlude,
    required this.clock,
    required this.color,
    required this.fontSize,
    required this.timeOffset,
  }) : super(repaint: clock);

  final LyricInterlude interlude;
  final LyricsClock clock;
  final Color color;
  final double fontSize;
  final Duration timeOffset;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) {
      return;
    }
    final totalMs = interlude.duration.inMilliseconds;
    if (totalMs <= 0) {
      return;
    }
    final elapsedMs =
        (clock.value + timeOffset - interlude.start).inMilliseconds;
    if (elapsedMs < 0 || elapsedMs >= totalMs) {
      return;
    }

    final snapshot = _resolveSnapshot(elapsedMs.toDouble(), totalMs.toDouble());
    if (snapshot == null) {
      return;
    }

    final diameter = fontSize * 0.3;
    final gap = fontSize * 0.18;
    final clusterWidth = diameter * 3 + gap * 2;
    final centerY = size.height / 2;
    final centerX = clusterWidth / 2;

    canvas.save();
    // 容器呼吸缩放绕整组圆点的中心进行。
    canvas.translate(centerX, centerY);
    canvas.scale(snapshot.scale);
    canvas.translate(-centerX, -centerY);

    for (var index = 0; index < 3; index++) {
      final alpha = (color.a * snapshot.opacity * snapshot.opacities[index])
          .clamp(0.0, 1.0);
      if (alpha <= 0.001) {
        continue;
      }
      final center = Offset(diameter / 2 + index * (diameter + gap), centerY);
      canvas.drawCircle(
        center,
        diameter / 2,
        Paint()..color = color.withValues(alpha: alpha),
      );
    }
    canvas.restore();
  }

  /// 按经过时间求出当前帧的三点状态；演出时长不足时返回 null 表示隐藏。
  _DotsSnapshot? _resolveSnapshot(double elapsedMs, double totalMs) {
    final delayEndMs = _enterHoldMs;
    final bodyMs = totalMs - delayEndMs - _exitTotalMs;
    if (bodyMs < _dotEnterTotalMs) {
      return null;
    }

    final bodyEndMs = delayEndMs + bodyMs;
    final internalMs = elapsedMs - delayEndMs;

    if (internalMs < 0) {
      return const _DotsSnapshot(opacities: [0, 0, 0], scale: 1, opacity: 0);
    }

    final fallback = bodyMs < _fallbackHoldThresholdMs;
    final periodMs = fallback
        ? bodyMs
        : bodyMs / math.max(1, (bodyMs / _breatheBasePeriodMs).floor());
    final segmentMs = (bodyMs + _dot3TrailingMs) / 3;
    final dot3DurationMs = bodyMs - segmentMs * 2;
    final dot3Target = segmentMs <= 0
        ? 0.0
        : (dot3DurationMs / segmentMs).clamp(0.0, 1.0);

    double dotFraction(double startDelay, double duration, double target) {
      if (internalMs <= startDelay || duration <= 0) {
        return 0;
      }
      final local = ((internalMs - startDelay) / duration).clamp(0.0, 1.0);
      return _lightingEasing.transform(local) * target;
    }

    List<double> dotOpacities(List<double> fractions) {
      return [
        for (var index = 0; index < 3; index++)
          (_inactiveDotOpacity +
                  (_activeDotOpacity - _inactiveDotOpacity) *
                      fractions[index].clamp(0.0, 1.0)) *
              _dotEnterAlpha(index, internalMs),
      ];
    }

    if (elapsedMs >= bodyEndMs) {
      final exitElapsedMs = elapsedMs - bodyEndMs;
      final fadeT =
          ((exitElapsedMs - (_exitTotalMs - _exitFadeMs)) / _exitFadeMs).clamp(
            0.0,
            1.0,
          );
      final opacity =
          _enterOpacity(internalMs) * (1 - _exitFadeEasing.transform(fadeT));

      final double scale;
      if (exitElapsedMs < _exitPhase1Ms) {
        scale =
            1 +
            _exitPhase1Easing.transform(exitElapsedMs / _exitPhase1Ms) *
                (_maxScale - 1);
      } else {
        final phase2T = ((exitElapsedMs - _exitPhase1Ms) / _exitPhase2Ms).clamp(
          0.0,
          1.0,
        );
        scale =
            _maxScale -
            _exitPhase2Easing.transform(phase2T) * (_maxScale - _minScale);
      }

      final trailing = (exitElapsedMs / _dot3TrailingMs).clamp(0.0, 1.0);
      return _DotsSnapshot(
        opacities: [
          _activeDotOpacity * _dotEnterAlpha(0, internalMs),
          _activeDotOpacity * _dotEnterAlpha(1, internalMs),
          (_inactiveDotOpacity +
                  (_activeDotOpacity - _inactiveDotOpacity) *
                      (dot3Target + (1 - dot3Target) * trailing)) *
              _dotEnterAlpha(2, internalMs),
        ],
        scale: scale,
        opacity: opacity,
      );
    }

    if (fallback) {
      return _DotsSnapshot(
        opacities: dotOpacities(const [1, 1, 1]),
        scale: 1,
        opacity: _enterOpacity(internalMs),
      );
    }

    final cycleT = (internalMs % periodMs) / periodMs;
    final breath = _breathingProgress(cycleT);
    final scale = breath <= 0.5
        ? 1 + (breath / 0.5) * (_maxScale - 1)
        : _maxScale - ((breath - 0.5) / 0.5) * (_maxScale - 1);

    return _DotsSnapshot(
      opacities: dotOpacities([
        dotFraction(0, segmentMs, 1),
        dotFraction(segmentMs, segmentMs, 1),
        dotFraction(segmentMs * 2, dot3DurationMs, dot3Target),
      ]),
      scale: scale,
      opacity: _enterOpacity(internalMs),
    );
  }

  static double _dotEnterAlpha(int index, double internalMs) {
    final t = ((internalMs - index * _dotEnterStaggerMs) / _dotEnterFadeMs)
        .clamp(0.0, 1.0);
    return t * t;
  }

  static double _enterOpacity(double internalMs) {
    return _enterFadeEasing.transform(
      (internalMs / _enterFadeMs).clamp(0.0, 1.0),
    );
  }

  static double _breathingProgress(double t) {
    if (t <= 0) {
      return 0;
    }
    if (t >= 1) {
      return 1;
    }
    final angle = 4 * math.pi * t;
    final s = math.sin(angle);
    final c = math.cos(angle);
    return t - 0.084 * s + 0.008 * (1 - c) + 0.0046 * s * (c - s);
  }

  @override
  bool shouldRepaint(covariant _InterludeDotsPainter oldDelegate) {
    return oldDelegate.interlude != interlude ||
        oldDelegate.color != color ||
        oldDelegate.fontSize != fontSize ||
        oldDelegate.timeOffset != timeOffset;
  }
}
